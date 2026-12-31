'use strict';

const select = selector => document.querySelector(selector);
const tabs = Array.from(document.querySelectorAll('[data-slide]'));
const preview = select('#preview');
const video = select('video');
const zoom = select('#preview img');
const screenImage = select('#screen img');
const locale = select('#locale');
const captions = {
  network: [
    '从一条线开始。跨江要桥，穿山要隧道。预算只够修一座桥时，你会把哪两站连起来？',
    'Rivers need bridges. Mountains need tunnels. You can afford one crossing. Which two stations would you connect?'
  ],
  compare: [
    '武汉这段线，最短走向要穿山两次。改沿山脚走，单程多 1.4 秒，省下两条隧道，还能收回 5 金。',
    'In Wuhan, skirting the ridge adds 1.4 seconds to the journey. You save two tunnels and get five coins back.'
  ],
  campaign: [
    '接手 12 座城市的 36 段战役。从 1990 年到 2035 年，老线路上的乘客还在等车，新区已经建到了江对岸。',
    'Guide 12 cities through 36 stages, from 1990 to 2035. Keep the old neighborhoods moving as new ones spring up across the river.'
  ],
  puzzle: [
    '12 道调度题，每一关都有自己的时限。留几个座位给返程的乘客，争取在最后一秒前拿到三星。',
    'Race the clock in 12 puzzles. Leave room for the return trip and get the last group home in time for three stars.'
  ],
  workshop: [
    '画出家乡的河道和山脊，布下车站，再定一条通关条件。先亲自跑通，再把关卡码交给朋友。',
    'Draw the rivers and ridges of your hometown, place the stops and set a goal. Solve it first, then send a friend the challenge code.'
  ]
};
let current = tabs[0];
const url = new URL(location.href);
let english = url.searchParams.get('lang') === 'en';
function showSlide(tab) {
  current = tab;
  for (const item of tabs) item.setAttribute('aria-pressed', String(item === tab));
  const key = tab.dataset.slide;
  select('#caption').textContent = captions[key][Number(english)];
  screenImage.src = key + '.webp';
  screenImage.alt = tab.textContent;
  zoom.alt = tab.textContent;
  select('#screen').setAttribute('aria-label', (english ? 'Enlarge ' : '放大') + tab.textContent);
}
function localize() {
  document.documentElement.lang = english ? 'en' : 'zh-CN';
  document.title = english ? 'Railweft · Metro strategy game' : '织轨 Railweft · 城市地铁调度游戏';
  for (const node of document.querySelectorAll('[data-en]')) {
    node.dataset.zh ||= node.textContent;
    node.textContent = english ? node.dataset.en : node.dataset.zh;
  }
  locale.textContent = english ? '中文' : 'EN';
  locale.lang = english ? 'zh-CN' : 'en';
  locale.setAttribute('aria-label', english ? '切换到中文' : 'Switch to English');
  select('dialog button').setAttribute('aria-label',english ? 'Close' : '关闭');
  select('.play').href = 'play.html' + (english ? '?lang=en' : url.searchParams.has('lang') ? '?lang=zh' : '');
  showSlide(current);
}
locale.addEventListener('click', () => {
  english = !english;
  url.searchParams.set('lang', english ? 'en' : 'zh');
  url.hash = location.hash;
  history.replaceState(null, '', url);
  localize();
});
for (const tab of tabs) {
  tab.addEventListener('click', () => showSlide(tab));
  tab.addEventListener('keydown', event => {
    if (!['ArrowLeft','ArrowRight'].includes(event.key)) return;
    event.preventDefault();
    const next = tabs[(tabs.indexOf(tab) + (event.key === 'ArrowRight' ? 1 : -1) + tabs.length) % tabs.length];
    next.focus();
    showSlide(next);
  });
}
select('#screen').addEventListener('click', () => {
  video.hidden = true;
  zoom.src = screenImage.src;
  zoom.hidden = false;
  preview.showModal();
});
select('#watch').addEventListener('click', () => {
  zoom.hidden = true;
  video.hidden = false;
  if (!video.getAttribute('src')) video.src = 'trailer.mp4';
  preview.showModal();
  video.play().catch(() => { /* Native controls remain available. */ });
});
preview.addEventListener('click', event => {
  if (event.target === preview || event.target === zoom) preview.close();
});
preview.addEventListener('close', () => video.pause());
localize();
