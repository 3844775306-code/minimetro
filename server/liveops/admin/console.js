"use strict";
const $ = (s, root = document) => root.querySelector(s);
const $$ = (s, root = document) => [...root.querySelectorAll(s)];
const esc = text => String(text ?? "").replace(/[&<>"']/g, x => ({"&":"&amp;", "<":"&lt;", ">":"&gt;", '"':"&quot;", "'":"&#39;"})[x]);
const icon = name => `<svg aria-hidden="true"><use href="#${name}"/></svg>`;
const num = n => n == null ? "—" : n.toLocaleString("zh-CN");
const clone = value => structuredClone(value);
const day = 86400;
const city = {paper:"纸城", london:"伦敦", paris:"巴黎", newyork:"纽约", berlin:"柏林", tokyo:"东京",
  shanghai:"上海", chongqing:"重庆", hongkong:"香港", wuhan:"武汉", guangzhou:"广州", beijing:"北京"};
const puzzle = {crossing:"一桥两岸", orbit:"环湖往返", handover:"紧急接管", lean:"精打细算", rush:"散场专车",
  junction:"三城联运", ridge:"山口快线", reserve:"沿园而行", relay:"双枢纽", tide:"逆向通勤", strait:"山海接力", twins:"双环之夜"};
const bonus = {standard:"标准开局", train:"增援 1 辆列车", crossings:"有河加 1 座桥，有山加 1 条隧道", carriage:"增援 1 节车厢"};
const platform = {windows:"Windows", android:"Android", web:"网页版"};
const tone = {news:"公告", update:"版本更新", service:"服务通知"};
const durations = {180:"3 分钟", 300:"5 分钟", 480:"8 分钟"};
const limits = {180:60, 300:110, 480:210};
const views = {
  overview:["数据总览","NETWORK OVERVIEW"], maps:["城市与解谜","ROUTE INSIGHTS"],
  notice:["调度公告","SERVICE BULLETIN"], event:["城市挑战","LIMITED CHALLENGE"],
  release:["投放与发布","RELEASE CONTROL"], history:["发布历史","EDITION LOG"]
};
const actions = {initial:"初始", publish:"发布", withdraw:"撤回", rollback:"回滚"};
const page = $("#page");
let token = "", expires = 0, state, work, report, period = 7, view = "overview";
let tab = "cities", previewEN = false, change = null, busy = false, conflict = false;
let timer, toastTimer, received = 0, cachedFields = {}, historyPage = null, cursor = [];
const now = () => Math.floor((performance.now() - received) / 1000) + state.now;
const localISO = n => new Date((n + 8 * 3600) * 1000).toISOString().slice(0, 16);
const date = (n, short = false) => n ? localISO(n).replace("T", " ").slice(short ? 5 : 0) : "—";
const stamp = text => Math.floor(Date.parse(text + ":00+08:00") / 1000) || 0;
const equal = (a,b) => {
  if (a === b) return true;
  if (!a || !b || typeof a !== "object" || typeof b !== "object") return false;
  return Object.keys(a).length === Object.keys(b).length && Object.keys(a).every(k => equal(a[k], b[k]));
};
const dirty = () => Boolean(state && work && !equal(work, state.draft || state.live));
const reach = c => c.platforms.map(k => platform[k]).join(" / ") + " · " + c.percent + "% · ≥ " + c.min_version;
const status = item => !item ? "未设置" : now() < item.starts ? "已排期" : now() >= item.ends ? "已结束" : "投放中";
const summary = item => item ? `${item.title} · ${date(item.starts,true)} 至 ${date(item.ends,true)}` : "关闭";
const badge = (label, color = "") => `<span class="badge ${color}">${esc(label)}</span>`;
const hint = msg => `<p class="sub">${esc(msg)}</p>`;
const goto = (key, title) => `<button class="link" data-goto="${key}">${title} ${icon("arrow")}</button>`;
const refreshError = "通道暂时不可用。请确认启动窗口仍在运行，再点刷新。";
function toast(message, warning = false) {
  const element = $("#toast");
  element.className = warning ? "bad" : "";
  element.textContent = message;
  element.hidden = false;
  clearTimeout(toastTimer);
  toastTimer = setTimeout(() => element.hidden = true, warning ? 7000 : 3400);
}

async function api(op, body = {}) {
  const headers = {"Content-Type":"application/json"};
  if (token) headers.Authorization = "Bearer " + token;
  let response;
  try {
    response = await fetch("/api/" + op, {method:"POST", credentials:"omit", cache:"no-store",
      headers, body:JSON.stringify(body), signal:AbortSignal.timeout(14000), redirect:"error"});
  } catch { throw Error(refreshError); }
  const result = await response.json().catch(() => null);
  if (response.status === 401 && op !== "login") resetSession("连接已结束，请重新打开启动器。");
  if (response.status === 409) {
    conflict = true;
    updateBar();
  }
  if (!response.ok || !result) throw Error(result?.error || refreshError);
  return result;
}

function resetSession(msg) {
  clearInterval(timer);
  $("#dialog").close();
  $("#entry").hidden = false;
  $("#console").hidden = true;
  $("#toast").hidden = true;
  token = "";
  state = report = work = historyPage = change = null;
  cachedFields = {};
  page.replaceChildren();
  $("#question").replaceChildren();
  $("#reason").value = $("#pass").value = "";
  $("#loginError").textContent = msg;
}

async function act(fn) {
  if (busy) return;
  busy = true;
  document.body.setAttribute("aria-busy", "true");
  try { await fn(); }
  catch (e) {
    if ($("#dialog").open) $("#formError").textContent = e.message;
    else if (!token) $("#loginError").textContent = e.message;
    else toast(e.message, true);
  } finally {
    document.body.removeAttribute("aria-busy");
    busy = false;
  }
}

function loadState(next) {
  state = next;
  received = performance.now();
  work = clone(state.draft || state.live);
  cachedFields = {};
  conflict = false;
}
function updateTime() {
  const seconds = Math.ceil((expires - performance.now()) / 1000);
  if (seconds <= 0) return resetSession("本次登录已到期，请重新打开启动器。");
  $("#time").textContent = "剩 " + Math.ceil(seconds / 60) + " 分";
  if (state) $$("[data-status]").forEach(el => el.textContent = status(state.live[el.dataset.status]));
}
async function fetchReport() {
  try {
    report = await api("overview");
    $("#reportIssue").textContent = "";
  } catch (e) {
    if (!token) throw e;
    report = null;
    $("#reportIssue").textContent = e.message;
  }
}
async function reload(reset = false) {
  const next = await api("state");
  if (!token) return;
  loadState(next);
  await fetchReport();
  if (!token) return;
  $("#entry").hidden = true;
  $("#console").hidden = false;
  await navigate(reset ? "overview" : view);
}
$("#login").addEventListener("submit", e => {
  e.preventDefault();
  act(async () => {
    $("#loginError").textContent = "";
    const body = {code:$("#pass").value.trim()};
    $("#pass").value = "";
    if (!/^[A-Za-z0-9_-]{43}$/.test(body.code)) throw Error("请使用启动器刚复制的完整登录码。");
    const auth = await api("login", body);
    token = auth.token;
    expires = performance.now() + auth.ttl * 1000;
    timer = setInterval(updateTime, 1000);
    updateTime();
    try { await reload(true); }
    catch (e) { resetSession("连接中断，请重新打开启动器。"); }
  });
});
async function logout() {
  try { await api("logout"); }
  finally { resetSession("已退出。再次使用请重新打开启动器。"); }
}
window.addEventListener("beforeunload", e => {
  if (dirty()) { e.preventDefault(); e.returnValue = true; }
});
window.addEventListener("pagehide", () => {
  if (token) resetSession("请重新打开启动器。");
});

async function navigate(next) {
  if (next === "history") {
    historyPage = await api("history", {before:state.revision + 1});
    cursor = [state.revision + 1];
  }
  view = next;
  previewEN = false;
  for (const el of $$("nav button")) {
    el.setAttribute("aria-current", String(view === el.dataset.view));
  }
  $("#heading").textContent = views[view][0];
  $("#section").textContent = views[view][1];
  $("#reportIssue").hidden = !["overview","maps"].includes(view) || Boolean(report);
  document.title = views[view][0] + " · 织轨调度台";
  render();
  $("#heading").focus({preventScroll:true});
  window.scrollTo(0,0);
}
function updateBar() {
  const editing = ["notice", "event", "release"].includes(view);
  $("#conflict").hidden = !conflict;
  $("#editBar").hidden = !editing;
  $("#draftDot").hidden = !dirty() && !state.draft;
  $("#draftState").textContent = `R${state.revision}  ·  ${dirty() ? "未保存" : state.draft ? "有草稿" : "已同步"}`;
  $("#draftState").classList.toggle("marked", dirty() || !!state.draft);
  if (!editing) return;
  $("#saveLabel").textContent = dirty() ? "有未保存的更改" : state.draft ? "草稿已保存 · " + date(state.edited,true) : "与线上版本一致";
  $('[data-act="reset"]').disabled = !dirty();
  $('[data-act="save"]').disabled = !dirty() || conflict;
  $('[data-act="review"]').disabled = dirty() || !state.draft || conflict;
}
function render() {
  updateBar();
  if (view === "overview") overview();
  if (view === "maps") insights();
  if (view === "notice" || view === "event") editor();
  if (view === "release") release();
  if (view === "history") editions();
}


// The report counts accounts by their latest sync, not sync operations or DAU.
function trend(rows) {
  const w = 640, h = 215, step = (w-48)/rows.length;
  const max = Math.max(4, ...rows.map(d => Math.max(d.bound,d.synced)));
  const cap = Math.ceil(max/4)*4;
  const y = n => 178 - 161 * n/cap;
  const bw = Math.min(19,step * .32);
  let svg = "";
  for (let i=0; i<=4; i++) {
    const cy = y(i*cap/4);
    svg += `<path class="guide" d="M34 ${cy}H636"/><text x="23" y="${cy+4}" text-anchor="end">${num(i*cap/4)}</text>`;
  }
  rows.forEach((item,i) => {
    const x = 34 + step*(i+.5);
    const title = period === 1 ? localISO(item.date).slice(11,16) : date(item.date,true).slice(0,5).replace("-","/");
    const details = `${title}   新增 ${item.bound}   最近同步 ${item.synced}`;
    const label = period === 7 || (period === 1 ? i % 4 === 0 : i % 5 === 1);
    svg += `<g tabindex="0" data-point="${details}" aria-label="${details}">
      <rect class="zone" x="${x-step/2}" y="4" width="${step}" height="180"/>
      <rect x="${x-bw-1}" y="${y(item.bound)}" rx="2" width="${bw}" height="${178-y(item.bound)}" class="jade"/>
      <rect x="${x+1}" y="${y(item.synced)}" rx="2" width="${bw}" height="${178-y(item.synced)}" class="orange"/>
      ${label ? `<text text-anchor="middle" x="${x}" y="203">${title}</text>` : ""}</g>`;
  });
  const sum = k => num(rows.reduce((total,d) => total + d[k],0));
  const empty = rows.every(d => !d.bound && !d.synced);
  return `<div class="row"><h2>账号变化</h2><div class="tabs">${[1,7,30].map(n => `<button data-days="${n}" aria-pressed="${n===period}">${n === 1 ? "今天" : n+" 天"}</button>`).join("")}</div></div>
    <div class="legend"><span>新绑定 <b>${sum("bound")}</b></span><span>最近同步 <b>${sum("synced")}</b></span></div>
    <div class="plot"><svg viewBox="0 0 ${w} ${h}" aria-label="按北京时间统计">${svg}</svg>${empty ? '<span>所选时段暂无记录</span>' : ""}</div>
    <p class="sub" id="value" aria-live="polite">按账号最后一次同步归属时段，每个账号只计一次。</p>`;
}

function liveBoard() {
  const row = (key,title,symbol) => {
    const item = state.live[key];
    return `<button class="station" data-goto="${key}">
      ${icon(symbol)}<span><strong>${title}</strong><small>${esc(item?.title || (key==="notice"?"暂无公告":"暂无挑战"))}</small></span>
      <b data-status="${key}">${status(item)}</b></button>`;
  };
  return `<section class="box online"><div class="row"><h2>线上时刻表</h2>${badge("R"+state.revision,"green")}</div>
    ${row("notice","调度公告","mail")}${row("event","城市挑战","flag")}
    <p class="sub">${esc(reach(state.live))}</p>${goto("release","管理投放")}</section>`;
}

function overview() {
  const metrics = [["已绑定账号", report?.accounts],["已同步账号",report?.synced],["有云端纪录",report?.progress],["有效会话",report?.sessions]];
  page.innerHTML = `<div class="summary">
      <div class="mast"><div class="kicker">RAILWEFT &nbsp; / &nbsp; 01</div><h2>调度日报</h2>
        <p>${date(report?.as_of || state.now)} &nbsp; 北京时间</p></div>
      <div class="metrics">${metrics.map(([name,n],i) => `<div><span>${name}</span><strong>${num(n)}</strong></div>`).join("")}</div></div>
    <div class="dashboard">
      <section class="box chart">${report ? trend(period === 1 ? report.hours : report.days.slice(-period)) : hint("统计暂不可用")}</section>
      ${liveBoard()}
    </div>
    <section class="box requests">
      <div><h2>近一小时请求</h2><p class="sub">进入账号服务限流记录的次数</p></div>
      ${[["send","申请发信"],["code","校验验证码"],["login","密码校验"]].map(([k,n])=>`<div><span>${n}</span><b>${num(report?.hour[k])}</b></div>`).join("")}
    </section>
    <p class="sub notes">统计仅覆盖当前绑定账号。有效会话可能来自同一账号的多台设备，不能用于推算在线人数。发信请求数包含未投递的申请。</p>`;
  for (const element of $$("[data-point]")) {
    const inspect = () => $("#value").textContent = element.dataset.point;
    element.addEventListener("pointerenter", inspect);
    element.addEventListener("focus", inspect);
  }
}

function insights() {
  if (!report) {page.innerHTML = hint("请点刷新重新读取统计。"); return;}
  const isCity = tab === "cities";
  const data = report[tab], names = isCity ? city : puzzle;
  const rows = Object.keys(names).map((k,i) => {
    const s = data[k];
    const v = s.stars;
    const segments = v.map((n,j) => `<rect class="star${j}" x="${v.slice(0,j).reduce((a,b)=>a+b,0)}" width="${n}" height="8"/>`).join("");
    return `<tr><td><small>${String(i+1).padStart(2,"0")}</small> ${names[k]}</td>
      <td>${isCity?num(s.played):s.median == null ? "—" : s.median + " 秒"}</td><td>${num(s.cleared)}</td>
      <td>${v.map(num).join("　/　")}</td>
      <td><svg class="bar" preserveAspectRatio="none" viewBox="0 0 ${Math.max(1,s.cleared)} 8">${segments}</svg></td></tr>`;
  });
  page.innerHTML = `<div class="box"><div class="row"><div class="tabs">
    ${["cities","puzzles"].map(k => `<button data-tab="${k}" aria-pressed="${k===tab}">${k==="cities"?"城市战役":"调度解谜"}</button>`).join("")}
    </div>${badge(date(report.as_of)+" · 北京")}</div>
    <p class="sub notes">${isCity?"常规成绩统计有该城市纪录的账号。战役独立统计，每人按最高星级计一次。":"只统计当前版解谜。至少 3 份用时纪录才显示中位数。每个账号按最高星级计一次。"}</p>
    <div class="scroll"><table><thead><tr><th>${isCity?"城市":"关卡"}</th><th>${isCity?"有常规成绩":"最佳用时中位数"}</th><th>${isCity?"战役通关":"通关账号"}</th><th>一星　/　二星　/　三星</th><th>星级分布</th></tr></thead>
    <tbody>${rows.join("")}</tbody></table></div></div>
    <p class="sub notes">只计已同步的纪录。没有未通关玩家的尝试数据，因此不计算通关率。</p>`;
}


function fresh(key) {
  const starts = Math.floor(now()/60)*60;
  const shared = {title:"", title_en:"", starts, ends:starts + 7*day};
  return key === "notice" ? {...shared, body:"",body_en:"",tone:"news"} :
    {...shared, city:"wuhan", seed:Math.floor(Math.random()*900000000)+1, bonus:"standard", seconds:300,target:55};
}
const options = (items, value) => Object.entries(items).map(([k,title]) =>
  `<option value="${esc(k)}" ${String(value)===k?"selected":""}>${esc(title)}</option>`).join("");
function input(key, label, type, attr = "", extra = "") {
  const val = work[view][key];
  const value = type==="datetime-local" ? localISO(val) : val;
  const id = "field-" + key;
  return `<div><label for="${id}">${label}</label>
    ${type==="textarea" ? `<textarea id="${id}" data-key="${key}" ${attr}>${esc(value)}</textarea>` :
    type==="select" ? `<select id="${id}" data-key="${key}">${options(attr,value)}</select>` :
    `<input id="${id}" type="${type}" data-key="${key}" value="${esc(value)}" ${attr}>`}
    ${extra}</div>`;
}

function sampleCard(key, item, en = false) {
  if (!item) return hint(key === "notice" ? "本版不显示公告。" : "本版不开放城市挑战。");
  const title = (en && item.title_en) || item.title || (en ? "Untitled" : "尚未填写标题");
  const data = key === "notice" ? `<p class="bodyCopy">${esc(en && item.body_en ? item.body_en : item.body || "…")}</p>` :
    `<p>${esc(en ? item.city.toUpperCase() : city[item.city])}　·　${esc(en ? item.seconds/60+" min" : durations[item.seconds])}</p>
     <strong>${en?"Deliver ":"送达 "}${num(item.target)}${en?" riders":" 人"}</strong>
     <p>${esc(en ? ({standard:"Standard",train:"+1 train",crossings:"Extra crossings",carriage:"+1 carriage"})[item.bonus] : bonus[item.bonus])}</p>
     <small>${en?"Seed":"种子"}　${esc(item.seed)}</small>`;
  const label = key === "notice" ? (en ? {news:"Notice",update:"Update",service:"Service"}[item.tone] : tone[item.tone]) : (en ? "City challenge" : "城市挑战");
  return `<article class="preview"><span class="kicker">${esc(label)}</span><h3>${esc(title)}</h3>${data}
    <footer>${date(item.starts,true)} — ${date(item.ends,true)}　UTC+8</footer></article>`;
}

function editor() {
  const item = work[view], notice = view==="notice";
  const title = views[view][0];
  const description = notice ? "可安排一条双语纯文本公告。" : "选定内置城市和地图种子，玩家在限时内比拼送达人数。";
  let content = `<div class="box compose">
    <div class="row"><h2>${title}</h2><label class="switch"><input id="enabled" type="checkbox" ${item?"checked":""}><span></span>${item?"启用":"关闭"}</label></div>
    ${hint(description)}`;
  if (item) {
    content += `<div class="form-grid">
      ${notice ? input("tone","类型","select",tone) : input("city","城市","select",city)}
      ${input("title","中文标题","text",'maxlength="26" placeholder="最多 26 字"')}
      </div>`;
    if (notice) content += input("body","中文正文","textarea",'rows="5" maxlength="360" placeholder="最多 360 字，8 行"');
    else content += `<div class="form-grid">
       ${input("seconds","游戏时长","select",durations)}
       ${input("target","送达目标（人）","number",'min="5" max="'+limits[item.seconds]+'"',`<small id="limit">可选 5–${limits[item.seconds]} 人</small>`)}
       ${input("seed","地图种子","number",'min="1" max="999999999"')}
       ${input("bonus","开局补给","select",bonus)}</div>`;
    content += `<details ${item.title_en?"open":""}><summary>英文版（选填）</summary>
      ${input("title_en","英文标题","text",'maxlength="48" placeholder="留空时使用中文"')}
      ${notice ? input("body_en","英文正文","textarea",'rows="4" maxlength="720" placeholder="Up to 720 characters"') : ""}
      </details>
      <div class="form-grid">
        ${input("starts","开始时间 · 北京","datetime-local")}
        ${input("ends","结束时间 · 北京","datetime-local")}
      </div>
      <p class="sub">排期最长 90 天。结束时间一到，玩家端会隐藏这项内容。</p>`;
  } else {
    content += `<div class="empty"><div class="stops"><i></i><i></i><i></i><i></i><i></i></div>
      <h3>${state.live[view]?"准备移除当前内容":"尚未安排"+title}</h3>
      ${hint("发布前，玩家端仍使用线上版本。")}
      <button data-act="enable">${cachedFields[view] ? "恢复输入" : "创建"+title} ${icon("arrow")}</button></div>`;
  }
  page.innerHTML = `<div class="editor">${content}</div>
    <div class="box previewPane"><div class="row"><h2>文案预览</h2>
      <div class="tabs"><button data-lang="zh" aria-pressed="${!previewEN}">中文</button><button data-lang="en" aria-pressed="${previewEN}">EN</button></div>
    </div><div id="sample"></div><p class="sub">${esc(reach(work))}</p>${goto("release","设置投放范围")}
      ${notice?"":hint("活动成绩仅保存在本机，独立于常规纪录和成就。已开始的挑战可打完。")}</div></div>`;
  updateSample();
}

function updateSample() {
  $("#sample").innerHTML = sampleCard(view, work[view], previewEN);
  if (view==="event" && work.event) {
    const max = limits[work.event.seconds];
    $("#field-target").max = max;
    $("#limit").textContent = "可选 5–"+max+" 人";
  }
}

function diff(base,next) {
  const rows = [];
  const add = (title, prev, value) => {
    if (!equal(prev,value)) rows.push(`<div><strong>${title}</strong><del>${esc(prev || "—")}</del><ins>${esc(value || "—")}</ins></div>`);
  };
  add("投放范围",reach(base),reach(next));
  for (const key of ["notice","event"]) {
    const a = base[key], b = next[key];
    const name = key==="notice"?"公告":"挑战";
    if (equal(a,b)) continue;
    const fields = {title:"标题", title_en:"英文标题", tone:"类型", body:"正文", body_en:"英文正文",
      starts:"开始", ends:"结束", city:"城市", seconds:"时长", seed:"种子", bonus:"补给", target:"送达目标"};
    for (const [k,n] of Object.entries(fields)) {
      const format = item => {
        if (!item || !(k in item)) return "";
        if (k==="starts" || k==="ends") return date(item[k]);
        return ({tone,city,bonus,seconds:durations})[k]?.[item[k]] ?? item[k];
      };
      add(name+" · "+n,format(a),format(b));
    }
  }
  return rows.length ? `<div class="changes">${rows.join("")}</div>` : hint("与线上版本一致。");
}

function release() {
  page.innerHTML = `<div class="editor"><div>
    <div class="box compose"><div class="row"><h2>投放范围</h2>${badge("公告与挑战共用")}</div>
    <div class="checks">${Object.keys(platform).map(k => `<label><input type="checkbox" data-platform="${k}" ${work.platforms.includes(k)?"checked":""}>${platform[k]}</label>`).join("")}</div>
    <div class="form-grid">
      <label>投放比例（%）<input id="percent" type="number" min="1" max="100" value="${esc(work.percent)}"></label>
      <label>最低版本<input id="version" type="text" maxlength="11" value="${esc(work.min_version)}"></label>
    </div>${hint("每次安装在本机固定分组。比例为预计覆盖面，修改范围会同时影响两项内容。")}
    <div id="probe"><div class="row"><h3>模拟可见性</h3><label><select id="device" aria-label="模拟平台">${options(platform,"windows")}</select></label></div>
    <div class="form-grid"><label>模拟版本<input id="build" maxlength="11" value="1.2.0"></label>
    <label>本机分组（1–100）<input id="group" type="number" value="1" min="1" max="100"></label></div>
    <label>查看时刻 · 北京<input id="clock" type="datetime-local" value="${localISO(now())}"></label>
    <div id="verdict" aria-live="polite"></div></div></div>
    <div class="box ops"><h2>版本管理</h2>
      <p>线上 R${state.revision}　·　${state.draft?"已保存草稿":"无草稿"}</p>
      <div class="row"><button data-act="discard" ${state.draft && !dirty()?"":"disabled"}>丢弃草稿</button>
      <button class="danger" data-act="withdraw" ${state.live.event || state.live.notice ? "":"disabled"}>撤下全部内容</button></div></div>
    </div><div class="box"><h2>相对线上 R${state.revision} 的改动</h2>
    <p class="sub">保存草稿不会触发投放。只有核对并确认发布后才会生效。</p>
    <div id="diff"></div><hr>${goto("notice","编辑公告")}${goto("event","编辑挑战")}</div></div>`;
  updateProbe();
}
function updateProbe() {
  const valid = /^[1-9]\d{0,2}(?:\.(?:0|[1-9]\d{0,2})){2}$/;
  const version = s => s.split(".").reduce((v,p)=>1000*v+Number(p),0);
  const build = $("#build").value, group = Number($("#group").value), clock = stamp($("#clock").value);
  let result = [];
  if (!valid.test(build) || !valid.test(work.min_version) || !Number.isInteger(group) || group<1 || group>100 || !clock) result.push("请检查版本、分组和时间");
  else if (!work.platforms.includes($("#device").value)) result.push("平台未选中");
  else if (version(build)<version(work.min_version) || version(build)<1002000) result.push("版本过低");
  else if (group>work.percent) result.push("分组未命中");
  else for (const key of ["notice","event"]) {
    const item = work[key];
    const label = !item ? "关闭" : clock<item.starts?"尚未开始":clock>=item.ends?"已结束":"可见";
    result.push(views[key][0]+" · "+label);
  }
  $("#verdict").textContent = result.join("　/　");
  $("#diff").innerHTML = diff(state.live,work);
}

function editions() {
  const entries = historyPage.entries.map(e => `<details class="box edition">
    <summary><b>R${e.revision}</b> ${badge(actions[e.action],e.action==="withdraw"?"orange":"green")}
      <strong>${esc(e.reason)}</strong><time>${e.issued ? date(e.issued) : "初始版本"}</time></summary>
    <div class="row"><p class="sub">${e.source==null?"":"来自 R"+e.source+"　"}${esc(reach(e.content))}</p>
    <button data-rollback="${e.revision}" ${e.revision===state.revision || equal(e.content,state.live)?"disabled":""}>回滚至 R${e.revision}</button></div>
    <div class="form-grid">${sampleCard("notice",e.content.notice)}${sampleCard("event",e.content.event)}</div>
    ${e.revision===state.revision ? "" : diff(state.live,e.content)}</details>`);
  page.innerHTML = `<p class="sub">线上 R${state.revision}　·　展开查看内容和版本差异。回滚沿用原排期，已过期的内容不会重新显示。</p>
    ${entries.join("")}<div class="row"><button data-act="prev" ${cursor.length>1?"":"disabled"}>上一页</button>
    <span>第 ${cursor.length} 页</span><button data-act="next" ${historyPage.more?"":"disabled"}>下一页</button></div>`;
}


function confirmAction(title, message, button, fn, reason = false, danger = false) {
  $("#dialogTitle").textContent = title;
  $("#question").innerHTML = message;
  $("#reasonBox").hidden = !reason;
  $("#reason").value = "";
  $("#reason").required = reason;
  $("#reason").disabled = !reason;
  $("#formError").textContent = "";
  $("#proceed").textContent = button;
  $("#proceed").className = danger ? "danger" : "primary";
  change = fn;
  $("#dialog").showModal();
  $(reason?"#reason":"#cancel").focus();
}
function protect(fn, text = "继续将丢失尚未保存的输入。") {
  if (dirty()) confirmAction("放弃本地更改？", hint(text), "放弃并继续", fn, false, true);
  else return fn();
}
async function edit(op, data, message) {
  const next = await api(op, {serial:state.serial,...data});
  if (!token) return;
  loadState(next);
  if (view==="history") await navigate("history");
  else render();
  toast(message);
}
function review(op, entry) {
  if (conflict) return toast("请先刷新版本。", true);
  if (dirty()) return toast("请先保存或还原输入。",true);
  const title = {publish:"发布草稿",withdraw:"撤下全部内容",rollback:"回滚至 R"+entry?.revision}[op];
  const next = op === "publish" ? state.draft : entry?.content;
  const note = op==="withdraw" ? "关闭公告与挑战并重置投放范围，保留已存草稿。玩家下次刷新时生效。"
    : op==="rollback" ? "按历史版本原有时间投放，已过期的内容不会重新显示。"
    : "公告与挑战会一同发布。已到开始时间的内容将立即可用。";
  confirmAction(title+"？", hint(note)+"<p>生成 R"+(state.revision+1)+"　·　北京时间</p>"+
    (next ? diff(state.live,next) : ""), "确认"+title, reason =>
      edit(op,entry?{reason,revision:entry.revision}:{reason},title+"成功"), true, op!=="publish");
}

$("#confirmForm").addEventListener("submit", e => {
  e.preventDefault();
  act(async () => {
    $("#formError").textContent = "";
    await change($("#reason").value.trim());
    $("#dialog").close();
  });
});
$("#cancel").onclick = () => $("#dialog").close();
$("#dialog").addEventListener("cancel", e => { if (busy) e.preventDefault(); });

function enable(on) {
  if (on) work[view] = cachedFields[view] || fresh(view);
  else {
    cachedFields[view] = work[view];
    work[view] = null;
  }
  render();
}

page.addEventListener("input", e => {
  const field = e.target;
  if (field.id === "enabled") return enable(field.checked);
  if (view==="release") {
    work.platforms = $$("[data-platform]:checked").map(el=>el.dataset.platform);
    work.percent = Number($("#percent").value);
    work.min_version = $("#version").value;
    updateProbe();
  } else if (field.dataset.key) {
    const k = field.dataset.key;
    work[view][k] = field.type==="datetime-local" ? stamp(field.value) :
      (field.type==="number" || k==="seconds" ? Number(field.value) : field.value);
    updateSample();
  }
  updateBar();
});
$("#console").addEventListener("click", e => {
  const el = e.target.closest("button");
  if (!el || el.disabled || !token) return;
  const d = el.dataset;
  act(async () => {
    if (d.goto || d.view) return navigate(d.goto || d.view);
    if (el.id==="reload") return protect(()=>reload());
    if (el.id==="logout") return protect(logout);
    if (d.days) {period=Number(d.days); return overview();}
    if (d.tab) {tab=d.tab; return insights();}
    if (d.lang) {
      previewEN = d.lang==="en";
      $$("[data-lang]").forEach(b=>b.setAttribute("aria-pressed",String(b===el)));
      return updateSample();
    }
    if (d.rollback) return review("rollback",historyPage.entries.find(entry=>entry.revision===Number(d.rollback)));
    switch (d.act) {
      case "enable": return enable(true);
      case "save": return edit("save",{config:work},"草稿已保存，线上版本未变");
      case "reset": return protect(()=>{work=clone(state.draft || state.live); cachedFields={}; render();});
      case "review": return review("publish");
      case "withdraw": return review("withdraw");
      case "discard": return confirmAction("丢弃已保存草稿？",hint("将恢复为线上设置，玩家端不会发生改变。"),
        "丢弃草稿",()=>edit("discard",{},"草稿已丢弃"),false,true);
      case "prev":
      case "next": {
        const forward = d.act==="next";
        const before = forward ? historyPage.entries.at(-1).revision : cursor.at(-2);
        historyPage = await api("history",{before});
        if (forward) cursor.push(before);
        else cursor.pop();
        editions();
        window.scrollTo(0,0);
        break;
      }
    }
  });
});
