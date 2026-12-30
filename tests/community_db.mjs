// 在隔离的 PGlite 中运行，与线上 Supabase 无连接。依赖 @electric-sql/pglite。
import { PGlite } from '@electric-sql/pglite'
import assert from 'node:assert/strict'
import { createHash } from 'node:crypto'
import { readFileSync, existsSync, mkdtempSync, rmSync } from 'node:fs'
import { execFileSync } from 'node:child_process'
import { tmpdir } from 'node:os'
import { resolve, join, dirname, basename } from 'node:path'

function example(slug) {
  const godot = process.env.METRO_GODOT
  if (!godot) return [JSON.parse(readFileSync(slug+'-meta.json','utf8')), readFileSync(slug+'.mt12','utf8').trim()]
  const file = resolve('data/samples',slug+'.mt12')
  const appData = mkdtempSync(join(tmpdir(), 'metro-review-'))
  try {
    const log = execFileSync(godot, ['--headless','--path','.', '--script','res://tools/review_creation.gd','--',file],
      {encoding:'utf8', windowsHide:true, timeout:90000,
       env:{...process.env, APPDATA:appData, XDG_DATA_HOME:appData, HOME:appData}})
    const match = log.match(/^METRO_CHECK_OK (.+)$/m)
    assert.ok(match,'The headless verifier did not accept '+slug)
    return [JSON.parse(match[1]), readFileSync(file,'utf8').trim()]
  } finally {
    if (dirname(appData)===resolve(tmpdir()) && basename(appData).startsWith('metro-review-')) {
      rmSync(appData,{recursive:true,force:true})
    }
  }
}

const sql = readFileSync(existsSync('supabase_schema.sql') ? 'supabase_schema.sql' : 'cloud/supabase_schema.sql', 'utf8')
const db = new PGlite()
const exec = s => db.exec(s)
const scalar = async (s, values = []) => Object.values((await db.query(s,values)).rows[0])[0]
const who = i => '10000000-0000-4000-b000-' + String(i).padStart(12,'0')
async function player(i) {
  await exec('reset role')
  await scalar("select set_config('request.jwt.claim.sub',$1,false)",[i ? who(i) : ''])
  await exec(i ? 'set role authenticated' : 'set role anon')
}
const call = (q, params = []) => scalar('select public.metro_' + q,params)
const catalog = q => call("catalog($1,'all',0)",[q])
const deny = q => assert.rejects(()=>exec(q),/permission denied/)
try {
  await exec(`
    create role anon nologin;
    create role authenticated nologin;
    create schema auth;
    create function auth.uid() returns uuid language sql stable as $$
      select nullif(current_setting('request.jwt.claim.sub',true),'')::uuid
    $$;`)
  if (process.argv.includes('--legacy')) {
    await exec(readFileSync('legacy.sql','utf8'))
    await exec(`select public.submit_best_score('classic','paper','${who(50)}','old',2000);`)
  }
  await exec(sql)
  await exec(sql)
  console.log("Schema installed twice")
  assert.equal(Number(await scalar("select metro_private.calendar_value('minimetro-daily-2026-12-29')%2147483648")),182645880)
  const id = createHash('sha256').update('a'.repeat(192)).digest('hex')
  const meta = {id,title:'江城',author:'test',kind:'puzzle',category:'free',city:'武汉',city_en:'Wuhan',count:8,stars:3,ticks:1234}
  // 仅测试数据库的包头和权限。模拟数据不能用作真实通关凭证。
  const payload = 'MT12.'+id+'.'+'a'.repeat(192)
  const post = data => call("publish($1::jsonb,$2)",[JSON.stringify(data),payload])
  await player(0)
  assert.deepEqual(await catalog(''),[])
  await deny("select public.metro_publish('{}','x')")
  await deny("select * from metro_private.creations")
  await deny("insert into public.metro_daily_scores(score) values (123)")
  if (process.argv.includes('--legacy')) {
    await deny("select public.submit_best_score('classic','paper',null,'xx',7)")
    assert.equal(await scalar('select count(*)::int from public.metro_best_scores'),0)
  }
  await player(1)
  await deny("select metro_private.review('x',true,null,'too early')")
  await deny("select * from metro_private.flags")
  await assert.rejects(post({...meta,stars:4}),/invalid puzzle/)
  await assert.rejects(post({...meta,actor:who(7)}),/invalid creation/)
  await assert.rejects(call("publish($1::jsonb,$2)",[JSON.stringify(meta),payload+'z']),/invalid creation/)
  assert.equal(await post(meta),'pending')
  assert.equal(await call("item($1)",[id]),null)
  assert.deepEqual(await catalog(''),[])
  await player(2)
  await assert.rejects(post(meta),/unavailable/)
  assert.equal(await call("unlist($1)",[id]),false)
  await exec('reset role')
  const review = data=>scalar("select metro_private.review($1,true,$2::jsonb,'offline check')",[id,JSON.stringify(data)])
  assert.equal(await review({...meta,title:'replaced'}),false)
  assert.equal(await review(meta),true)
  await player(0)
  assert.equal(await call("item($1)",[id]),payload)
  const [publicRow]=await catalog("wuh")
  assert.equal(publicRow.title,meta.title)
  assert(!('owner_id' in publicRow) && !('payload' in publicRow))
  await player(1)
  assert.equal(await call("react($1,5,true)",[id]),false)
  await player(2)
  assert.equal(await call("react($1,6,false)",[id]),false)
  assert.equal(await call("react($1,5,true)",[id]),true)
  assert.equal(await call("react($1,4,true)",[id]),true)
  assert.equal((await catalog("江"))[0].average,4)
  assert.equal((await catalog(''))[0].reviews,1)
  for(const i of [2,2,3,4]) {
    await player(i)
    assert.equal(await call("flag($1,'spam')",[id]),true)
    assert.equal((await catalog('')).length, i===4 ? 0 : 1)
  }
  assert.equal(await call("item($1)",[id]),null)
  await exec('reset role')
  assert.equal(await review(meta),true)
  await player(1)
  assert.equal(await call("unlist($1)",[id]),true)
  assert.equal(await call("item($1)",[id]),null)
  console.log("Catalog, author, feedback, duplicate reports, moderation and withdrawal passed")
  if (process.argv.includes('--examples')) {
    for (const slug of ['wuhan','chongqing']) {
      const [receipt, code] = example(slug)
      await player(1)
      assert.equal(await call('publish($1::jsonb,$2)',[JSON.stringify(receipt),code]),'pending')
      await player(0)
      assert.equal(await call('item($1)',[receipt.id]),null)
      await exec('reset role')
      assert.equal(await scalar("select metro_private.review($1,true,$2::jsonb,'verified example')",[receipt.id,JSON.stringify(receipt)]),true)
      await player(0)
      assert.equal(await call('item($1)',[receipt.id]),code)
      assert.deepEqual((await catalog(receipt.title))[0],{...receipt,average:0,reviews:0})
    }
    console.log('Two real Godot packages passed publishing, review, catalog and download')
    await player(1)
  }
  const stats = {mode:'classic',city:'wuhan',day:'',seed:0,score:42,ticks:10000,
    generated:50,delivered:42,riding:5,waiting:3,fares:0,stations:5}
  const submit = patch => call("result($1::jsonb,'rider')",[JSON.stringify({...stats,...patch})])
  for(const bad of [{score:43},{other:99},{mode:'campaign'},{riding:50},{city:'invalid'},{score:-1},{ticks:5},{fares:1},{mode:'development',fares:999},{mode:'endless',score:43},{day:'2025-01-01'}]){
    assert.equal(await submit(bad),false)
  }
  assert.equal(await submit({}),true)
  assert.equal(await submit({mode:'development_manager',fares:125,score:125}),true)
  assert.equal(await submit({mode:'classic_endless_manager',score:14}),true)
  assert.equal(await scalar('select score from public.metro_best_scores where mode=\'classic\''),42)
  await deny('select player_id from public.metro_best_scores')
  await deny('select player_id from public.metro_daily_scores')
  await deny('select uploader_id from public.metro_maps')
  await exec('reset role')
  assert.equal(await scalar('select player_id from public.metro_best_scores where checked limit 1'),who(1))
  // 一个热门分榜有超过 1,000 人，另一个分榜仅有一名低分玩家。
  await exec(`
    insert into public.metro_best_scores(mode,city_id,player_id,display_name,score,checked)
      select 'classic','london',gen_random_uuid(),'a',n,true from generate_series(1,1100) n;
    insert into public.metro_best_scores(mode,city_id,player_id,display_name,score,checked)
      values ('classic','london',gen_random_uuid(),'unverified',10000,false);
    insert into public.metro_daily_scores(date,player_id,display_name,score,checked)
      select (now() at time zone 'UTC')::date-1,gen_random_uuid(),'day',n,true from generate_series(1,500) n;`)
  await player(0)
  assert.equal(await scalar("select count(*)::int from public.metro_best_top where city_id='london'"),10)
  assert.equal(await scalar("select max(score) from public.metro_best_top where city_id='london'"),1100)
  assert.equal(await scalar("select min(score) from public.metro_best_top where city_id='london'"),1091)
  assert.equal(await scalar("select score from public.metro_best_top where mode='classic' and city_id='wuhan'"),42)
  assert.equal(await scalar("select count(*)::int from public.metro_daily_top"),10)
  await player(1)
  const day=await scalar("select to_char(now() at time zone 'UTC','YYYY-MM-DD')")
  const value = s => [...s].reduce((v,c)=>(v*33+c.charCodeAt(0))>>>0,5381)
  const seed=value('minimetro-daily-'+day)%2147483648
  const city='paper london paris newyork berlin tokyo shanghai chongqing hongkong wuhan guangzhou beijing'.split(' ')[value('minimetro-daily-city-'+day)%12]
  assert.equal(await submit({mode:'daily',seed:seed+1,city,day}),false)
  assert.equal(await submit({mode:'daily',seed,city,day}),true)
  assert.equal(await submit({mode:'daily',seed,city,day}),false)
  const map={p_id:'custom_1',p_name_zh:'青城',p_author:'maker',p_width:90,p_rivers:[[[1,2],[3,4],[5,6]]],p_start_lines:2,p_start_trains:2,p_start_carriages:0,p_start_interchanges:1,p_start_bridges:3}
  const writeMap=patch=>call("map($1::jsonb)",[JSON.stringify({...map,...patch})])
  for (const bad of [{p_width:300},{p_id:'paper'},{p_start_trains:100000},{p_start_lines:0},{p_author:null},{p_uploader_id:who(3)}]){
    assert.equal(await writeMap(bad),false)
  }
  assert.equal(await writeMap(),true)
  await player(2)
  assert.equal(await writeMap(),false)
  assert.equal(await scalar('select count(*)::int from public.metro_maps'),0)
  await exec('reset role')
  await exec("insert into metro_private.bans(actor,note) values ('"+who(2)+"','test')")
  await player(2)
  await assert.rejects(submit({}),/not permitted/)
  console.log('Scores, city/day, one attempt, bans and map ownership passed')
  console.log('COMMUNITY DB PASSED')
} catch(e) {
  console.error(e.message,e.detail,e.hint,e.where,e.position,e.stack?.slice(0,620))
  process.exitCode=1
} finally { await db.close() }
