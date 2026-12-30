-- 织轨 Railweft · 适用于新库及旧版 metro_* 表。先在隔离项目确认，再与客户端一同切换。
-- 保留旧表数据，撤销旧的匿名写入权限。未核验的既有成绩默认不进入新版公开榜。
begin;
create table if not exists public.metro_daily_scores (
  id bigint generated always as identity primary key,
  date date not null,
  player_id uuid not null,
  display_name text not null check (char_length(btrim(display_name)) between 1 and 16),
  score integer not null check (score >= 0),
  created_at timestamptz not null default now(),
  unique (date, player_id)
);

create table if not exists public.metro_best_scores (
  id bigint generated always as identity primary key,
  mode text not null check (mode in ('classic', 'endless', 'manager')),
  city_id text not null,
  player_id uuid not null,
  display_name text not null check (char_length(btrim(display_name)) between 1 and 16),
  score integer not null check (score >= 0),
  updated_at timestamptz not null default now(),
  unique (mode, city_id, player_id)
);

create table if not exists public.metro_maps (
  id text primary key,
  name_zh text not null,
  name_en text,
  author text not null,
  width real not null default 100.0 check (width between 40.0 and 240.0),
  rivers jsonb not null check (jsonb_typeof(rivers) = 'array'),
  start_lines integer not null default 3,
  start_trains integer not null default 3,
  start_carriages integer not null default 0,
  start_interchanges integer not null default 0,
  start_bridges integer not null default 2,
  uploader_id uuid,
  downloads integer not null default 0,
  created_at timestamptz not null default now()
);

create index if not exists metro_daily_scores_date_score_idx
  on public.metro_daily_scores (date desc, score desc);
create index if not exists metro_best_scores_board_idx
  on public.metro_best_scores (mode, city_id, score desc);
create index if not exists metro_maps_created_idx
  on public.metro_maps (created_at desc);

-- ---------------------------------------------------------------------------
-- RLS：只开放读；写操作只通过下面的 RPC
-- ---------------------------------------------------------------------------

alter table public.metro_best_scores drop constraint if exists metro_best_scores_mode_check;
alter table public.metro_best_scores add constraint metro_best_scores_mode_check check (
  mode in ('classic','endless','manager','classic_endless_manager','development',
           'development_endless','development_manager','development_endless_manager'));
alter table public.metro_daily_scores add column if not exists checked boolean not null default false;
alter table public.metro_best_scores add column if not exists checked boolean not null default false;
alter table public.metro_maps add column if not exists visible boolean not null default true;
alter table public.metro_daily_scores enable row level security;
alter table public.metro_best_scores enable row level security;
alter table public.metro_maps enable row level security;
revoke all on public.metro_daily_scores, public.metro_best_scores, public.metro_maps
  from public, anon, authenticated;
-- 每个城市和模式独立截取前十名。分数相同时，先入榜的记录排在前面。
-- 客户端无须读取认证 UUID，视图以调用者权限执行并沿用基础表的可见性规则。
grant select (id,date,display_name,score) on public.metro_daily_scores to anon, authenticated;
grant select (id,mode,city_id,display_name,score) on public.metro_best_scores to anon, authenticated;
grant select (id,name_zh,name_en,author,width,rivers,start_lines,start_trains,start_carriages,
  start_interchanges,start_bridges,downloads,created_at) on public.metro_maps to anon, authenticated;

create or replace view public.metro_daily_top with (security_invoker=true) as
  select date,display_name,score,place from (
    select date,display_name,score,row_number() over(partition by date order by score desc,id) as place
    from public.metro_daily_scores where date between (now() at time zone 'UTC')::date-7 and (now() at time zone 'UTC')::date+1
  ) as ranked where place<=10;
create or replace view public.metro_best_top with (security_invoker=true) as
  select mode,city_id,display_name,score,place from (
    select mode,city_id,display_name,score,row_number() over(partition by mode,city_id order by score desc,id) as place
    from public.metro_best_scores
  ) as ranked where place<=10;
revoke all on public.metro_daily_top, public.metro_best_top from public, anon, authenticated;
grant select on public.metro_daily_top, public.metro_best_top to anon, authenticated;

drop policy if exists "daily scores are public" on public.metro_daily_scores;
create policy "daily scores are public" on public.metro_daily_scores for select
  to anon, authenticated using (checked);
drop policy if exists "best scores are public" on public.metro_best_scores;
create policy "best scores are public" on public.metro_best_scores for select
  to anon, authenticated using (checked);
drop policy if exists "maps are public" on public.metro_maps;
create policy "maps are public" on public.metro_maps for select
  to anon, authenticated using (visible);

-- 旧函数可能已经被授予 EXECUTE，单独授权新函数不能关闭旧入口。
do $audit$
declare signature text;
begin
  foreach signature in array array[
    'public.submit_daily_score(date,uuid,text,integer)',
    'public.submit_best_score(text,text,uuid,text,integer)',
    'public.upload_metro_map(text,text,text,text,real,jsonb,integer,integer,integer,integer,integer,uuid)'
  ] loop
    if to_regprocedure(signature) is not null then
      execute 'revoke execute on function ' || signature || ' from public, anon, authenticated';
    end if;
  end loop;
end $audit$;

create schema if not exists metro_private;
revoke all on schema metro_private from public, anon, authenticated;
grant usage on schema metro_private to anon, authenticated;

create table if not exists metro_private.creations (
  id text primary key check (id ~ '^[0-9a-f]{64}$'),
  owner_id uuid not null,
  meta jsonb not null,
  payload text not null check (octet_length(payload) between 78 and 524288),
  status text not null default 'pending'
    check (status in ('pending','public','held','rejected','withdrawn')),
  created_at timestamptz not null default now(),
  reviewed_at timestamptz
);
create index if not exists metro_owner_time on metro_private.creations(owner_id,created_at desc);
create index if not exists metro_visible_time on metro_private.creations(created_at desc,id) where status='public';

create table if not exists metro_private.reactions (
  item_id text not null references metro_private.creations(id) on delete cascade,
  actor uuid not null,
  rating smallint not null check (rating between 0 and 5),
  favorite boolean not null,
  primary key (item_id, actor)
);
create index if not exists metro_favorites on metro_private.reactions(actor,item_id) where favorite;
create table if not exists metro_private.flags (
  item_id text not null references metro_private.creations(id) on delete cascade,
  actor uuid not null,
  reason text not null check (reason in ('spam','broken','abuse')),
  flagged_at timestamptz not null default now(),
  resolved boolean not null default false,
  primary key (item_id, actor)
);
create index if not exists metro_open_flags on metro_private.flags(item_id,flagged_at) where not resolved;
create table if not exists metro_private.reviews (
  item_id text not null references metro_private.creations(id),
  decided_at timestamptz not null default clock_timestamp(),
  reviewer text not null default current_user,
  approved boolean not null,
  note text not null
);
create index if not exists metro_item_review on metro_private.reviews(item_id,decided_at desc);
create table if not exists metro_private.results (
  player uuid not null, entry jsonb not null, submitted_at timestamptz not null default now()
);
create index if not exists metro_player_time on metro_private.results(player,submitted_at desc);
create table if not exists metro_private.bans (
  actor uuid primary key, note text not null, until_at timestamptz not null default 'infinity'
);

alter table metro_private.creations enable row level security;
alter table metro_private.reactions enable row level security;
alter table metro_private.flags enable row level security;
alter table metro_private.reviews enable row level security;
alter table metro_private.results enable row level security;
alter table metro_private.bans enable row level security;
revoke all on all tables in schema metro_private from public, anon, authenticated;

create or replace function metro_private.actor() returns uuid
language plpgsql stable set search_path = '' as $$
declare who uuid := auth.uid();
begin
  if who is null or exists(select 1 from metro_private.bans b where b.actor=who and b.until_at>now()) then
    raise exception 'not permitted' using errcode='42501';
  end if;
  return who;
end;
$$;

-- 只返回白名单元数据。原始分享包按需下载，作者账号、举报和收藏不在目录中。
create or replace function metro_private.catalog(p_query text,p_category text,p_offset int)
returns jsonb language sql stable security definer set search_path = '' as $$
  select coalesce(jsonb_agg(rowdata order by published desc,id),'[]'::jsonb) from (
    select c.id,c.created_at as published,
      c.meta || jsonb_build_object('average',s.average,'reviews',s.reviews) as rowdata
    from (
      select id,meta,created_at from metro_private.creations
      where status='public'
      and (p_category='all' or meta->>'kind'=p_category or meta->>'category'=p_category)
      and (p_query='' or strpos(lower(concat_ws(' ',meta->>'title',meta->>'author',meta->>'city',meta->>'city_en')),
          lower(left(p_query,64)))>0)
      order by created_at desc,id limit 21 offset greatest(0,least(10000,p_offset))
    ) c
    cross join lateral (
      select coalesce(round(avg(r.rating),1),0) as average,count(*) as reviews
      from metro_private.reactions r where r.item_id=c.id and r.rating>0
    ) s
  ) items;
$$;

create or replace function metro_private.item(p_id text) returns text
language sql stable security definer set search_path = '' as $$
  select payload from metro_private.creations where id=p_id and status='public';
$$;

create or replace function metro_private.publish(p_meta jsonb,p_payload text) returns text
language plpgsql security definer set search_path = '' as $$
declare who uuid := metro_private.actor(); k text := p_meta->>'id';
begin
  if p_meta is null or p_payload is null or jsonb_typeof(p_meta)<>'object'
    or octet_length(p_meta::text)>3000 or octet_length(p_payload) not between 78 and 524288
    or not p_meta ?& array['id','title','author','kind','category','city','city_en','count']
    or p_meta - array['id','title','author','kind','category','city','city_en','count','stars','ticks'] <> '{}'::jsonb
    or exists(select from jsonb_each(p_meta) e where
      (e.key not in ('count','stars','ticks') and
        (jsonb_typeof(e.value)<>'string' or char_length(btrim(p_meta->>e.key)) not between 1 and 80
        or p_meta->>e.key ~ '[[:cntrl:]]'))
      or (e.key in ('count','stars','ticks') and jsonb_typeof(e.value)<>'number'))
    or char_length(p_meta->>'title')>48 or char_length(p_meta->>'author')>24
    or k !~ '^[0-9a-f]{64}$' or left(p_payload,70) <> ('MT12.'||k||'.')
    or substring(p_payload from 71) !~ '^[a-zA-Z0-9+/]+={0,2}$'
    or encode(sha256(convert_to(substring(p_payload from 71),'UTF8')),'hex') <> k
    or (p_meta->>'count')::int not between 1 and 2000 then
    raise exception 'invalid creation';
  end if;
  if p_meta->>'kind'='puzzle' then
    if not p_meta ?& array['stars','ticks'] or (p_meta->>'stars')::int not between 1 and 3
      or (p_meta->>'ticks')::int not between 1 and 36000 or (p_meta->>'count')::int not between 3 and 96
      or p_meta->>'category' not in ('free','loop','lean','hubs','twins') then
      raise exception 'invalid puzzle';
    end if;
  elsif p_meta->>'kind'<>'replay' or p_meta->>'category'<>'replay' or p_meta ?| array['stars','ticks'] then
    raise exception 'invalid replay';
  end if;
  perform pg_advisory_xact_lock(hashtextextended(who::text,0));
  if (select count(*) from metro_private.creations where owner_id=who and created_at>now()-interval '1 day')>=12 then
    raise exception 'creation quota';
  end if;
  insert into metro_private.creations as c(id,owner_id,meta,payload) values(k,who,p_meta,p_payload)
    on conflict(id) do update set status='pending',created_at=now(),reviewed_at=null
    where c.owner_id=who and c.status='withdrawn' and c.payload=p_payload and c.meta=p_meta;
  if not found then raise exception 'unavailable'; end if;
  return 'pending';
end;
$$;

create or replace function metro_private.react(p_id text,p_rating int,p_favorite boolean)
returns boolean language plpgsql security definer set search_path = '' as $$
declare who uuid := metro_private.actor();
begin
  if p_rating not between 0 and 5 or p_rating is null or p_favorite is null or not exists (
      select 1 from metro_private.creations where id=p_id and status='public' and (owner_id<>who or p_rating=0)) then
    return false;
  end if;
  insert into metro_private.reactions(item_id,actor,rating,favorite) values(p_id,who,p_rating,p_favorite)
    on conflict(item_id,actor) do update set rating=excluded.rating,favorite=excluded.favorite;
  return true;
end;
$$;

create or replace function metro_private.flag(p_id text,p_reason text)
returns boolean language plpgsql security definer set search_path = '' as $$
declare who uuid := metro_private.actor();
begin
  perform 1 from metro_private.creations where id=p_id and status='public' and owner_id<>who for update;
  if not found then return false; end if;
  insert into metro_private.flags(item_id,actor,reason) values(p_id,who,p_reason)
    on conflict(item_id,actor) do update set reason=excluded.reason where not metro_private.flags.resolved;
  if not found then return false; end if;
  if (select count(*) from metro_private.flags where item_id=p_id and not resolved)>=3 then
    update metro_private.creations set status='held' where id=p_id;
  end if;
  return true;
end;
$$;

create or replace function metro_private.unlist(p_id text)
returns boolean language plpgsql security definer set search_path = '' as $$
declare who uuid := metro_private.actor();
begin
  update metro_private.creations set status='withdrawn'
    where id=p_id and owner_id=who and status in ('pending','public');
  return found;
end;
$$;

-- 仅审核人员可执行。客户端无授权。通过时必须提供离线复算工具核对后的完整元数据。
create or replace function metro_private.review(p_id text,p_approve boolean,p_checked jsonb,p_note text)
returns boolean language plpgsql security invoker set search_path = '' as $$
begin
  if p_note is null or char_length(btrim(p_note)) not between 1 and 500 then raise exception 'note required'; end if;
  update metro_private.creations set status=case when p_approve then 'public' else 'rejected' end,reviewed_at=now()
  where id=p_id and status in ('pending','held','public') and (not p_approve or meta=p_checked);
  if not found then return false; end if;
  update metro_private.flags set resolved=true where item_id=p_id and not resolved;
  insert into metro_private.reviews(item_id,approved,note) values(p_id,p_approve,p_note);
  return true;
end;
$$;

-- 复用 Godot 的日历选城与种子规则。城市顺序与 data/score_audit.gd 保持一致。
create or replace function metro_private.calendar_value(label text) returns bigint
language plpgsql immutable strict set search_path = '' as $$
declare v bigint:=5381; i int;
begin
  for i in 1..char_length(label) loop
    v:=(v*33+ascii(substr(label,i,1)))%4294967296;
  end loop;
  return v;
end;
$$;

create or replace function metro_private.result(p_data jsonb,p_name text)
returns boolean language plpgsql security definer set search_path = '' as $$
declare
  who uuid := metro_private.actor();
  mode_key text := p_data->>'mode';
  city text := p_data->>'city';
  today date := (now() at time zone 'UTC')::date;
  d date;
  ids constant text[] := array['paper','london','paris','newyork','berlin','tokyo',
    'shanghai','chongqing','hongkong','wuhan','guangzhou','beijing'];
  score_value bigint;
  total bigint;
  riders bigint;
  fares bigint;
  measure bigint;
  development boolean;
begin
  if p_data is null or jsonb_typeof(p_data)<>'object' or p_name is null or char_length(btrim(p_name)) not between 1 and 16
    or p_name ~ '[[:cntrl:]]' or octet_length(p_data::text)>1024
    or not p_data ?& array['mode','city','day','seed','score','ticks','generated','delivered','riding','waiting','fares','stations']
    or p_data - array['mode','city','day','seed','score','ticks','generated','delivered','riding','waiting','fares','stations'] <> '{}'::jsonb
    or exists(select from jsonb_each(p_data) e where
      (case when e.key in ('mode','city','day') then jsonb_typeof(e.value)<>'string'
        else jsonb_typeof(e.value)<>'number' or e.value::text !~ '^[0-9]{1,10}$' end))
    or mode_key not in ('daily','classic','endless','manager','classic_endless_manager','development',
        'development_endless','development_manager','development_endless_manager')
    or not city=any(ids) then return false;
  end if;
  score_value:=(p_data->>'score')::bigint;
  riders:=(p_data->>'delivered')::bigint;
  total:=(p_data->>'generated')::bigint;
  fares:=(p_data->>'fares')::bigint;
  development:=mode_key like 'development%';
  measure:=case when development then fares else riders end;
  if score_value>100000000 or (p_data->>'ticks')::bigint not between 1 and 2147483647
    or (p_data->>'stations')::bigint not between 3 and 60
    or total<>(p_data->>'waiting')::bigint+(p_data->>'riding')::bigint+riders
    or total>4+(p_data->>'ticks')::bigint/4
    or (development and fares not between riders*2 and riders*6)
    or (not development and fares<>0)
    or (mode_key not like '%endless%' and score_value<>measure) or score_value>measure
    then return false;
  end if;
  perform pg_advisory_xact_lock(hashtextextended(who::text,1));
  if (select count(*) from metro_private.results where player=who and submitted_at>now()-interval '1 minute')>=12
    then return false; end if;
  if mode_key='daily' then
    if p_data->>'day' !~ '^[0-9]{4}-[0-9]{2}-[0-9]{2}$' then return false; end if;
    d:=(p_data->>'day')::date;
    if d not between today-1 and today+1
      or (p_data->>'seed')::bigint<>metro_private.calendar_value('minimetro-daily-'||to_char(d,'YYYY-MM-DD'))%2147483648
      or city<>ids[1+metro_private.calendar_value('minimetro-daily-city-'||to_char(d,'YYYY-MM-DD'))%12]
      then return false; end if;
    insert into public.metro_daily_scores(date,player_id,display_name,score,checked)
      values(d,who,btrim(p_name),score_value,true) on conflict(date,player_id) do nothing;
    if not found then return false; end if;
  else
    if p_data->>'day'<>'' or (p_data->>'seed')::bigint<>0 then return false; end if;
    insert into public.metro_best_scores as old(mode,city_id,player_id,display_name,score,checked)
      values(mode_key,city,who,btrim(p_name),score_value,true)
      on conflict(mode,city_id,player_id) do update
      set display_name=excluded.display_name,score=excluded.score,checked=true,updated_at=now()
      where not old.checked or old.score<excluded.score;
  end if;
  insert into metro_private.results(player,entry) values(who,p_data);
  return true;
end;
$$;

-- 原地图大厅保留下载，新增和更新必须以当前账号写入，需审核可见性。
create or replace function metro_private.map(p_data jsonb)
returns boolean language plpgsql security definer set search_path = '' as $$
declare who uuid:=metro_private.actor();
begin
  if p_data is null or octet_length(p_data::text)>524288
    or not p_data ?& array['p_id','p_name_zh','p_author','p_rivers','p_width','p_start_lines','p_start_trains',
      'p_start_carriages','p_start_interchanges','p_start_bridges']
    or jsonb_typeof(p_data)<>'object'
    or exists(select 1 from jsonb_each(p_data) e where case
      when e.key in ('p_id','p_name_zh','p_name_en','p_author') then jsonb_typeof(e.value)<>'string'
        or char_length(btrim(p_data->>e.key)) not between 1 and 128 or (p_data->>e.key) ~ '[[:cntrl:]]'
      when e.key='p_width' then jsonb_typeof(e.value)<>'number'
      when e.key in ('p_start_lines','p_start_trains','p_start_carriages','p_start_interchanges','p_start_bridges')
        then jsonb_typeof(e.value)<>'number' or e.value::text !~ '^[0-9]{1,2}$'
      else e.key<>'p_rivers' end)
    or p_data->>'p_id' !~ '^(custom|hall)_[A-Za-z0-9_-]+$'
    or char_length(p_data->>'p_name_zh')>80 or char_length(coalesce(p_data->>'p_name_en',''))>80
    or char_length(p_data->>'p_author')>24
    or (p_data->>'p_width')::numeric not between 40 and 240
    or (p_data->>'p_start_lines')::int not between 1 and 20
    or (p_data->>'p_start_trains')::int not between 1 and 60
    or (p_data->>'p_start_carriages')::int>60 or (p_data->>'p_start_interchanges')::int>30
    or (p_data->>'p_start_bridges')::int>60
    or jsonb_typeof(p_data->'p_rivers')<>'array' or jsonb_array_length(p_data->'p_rivers') not between 1 and 129
    then return false; end if;
  insert into public.metro_maps as m(id,name_zh,name_en,author,width,rivers,start_lines,start_trains,
      start_carriages,start_interchanges,start_bridges,uploader_id,visible)
  values(p_data->>'p_id',p_data->>'p_name_zh',p_data->>'p_name_en',p_data->>'p_author',(p_data->>'p_width')::real,
      p_data->'p_rivers',(p_data->>'p_start_lines')::int,(p_data->>'p_start_trains')::int,
      (p_data->>'p_start_carriages')::int,(p_data->>'p_start_interchanges')::int,(p_data->>'p_start_bridges')::int,who,false)
  on conflict(id) do update set name_zh=excluded.name_zh,name_en=excluded.name_en,author=excluded.author,
    width=excluded.width,rivers=excluded.rivers,start_lines=excluded.start_lines,start_trains=excluded.start_trains,
    start_carriages=excluded.start_carriages,start_interchanges=excluded.start_interchanges,
    start_bridges=excluded.start_bridges,visible=false where m.uploader_id=who;
  return found;
end;
$$;

create or replace function metro_private.increment(p_id text)
returns void language sql security definer set search_path = '' as $$
  update public.metro_maps set downloads=downloads+1 where id=p_id and visible;
$$;

-- 使用 security invoker 的公开入口。私有实现固定空搜索路径，并在写操作中强制校验身份。
revoke all on all functions in schema metro_private from public, anon, authenticated;

create or replace function public.metro_catalog(p_query text,p_category text,p_offset int) returns jsonb
language sql stable security invoker set search_path = '' as $$
  select metro_private.catalog(p_query,p_category,p_offset);
$$;
revoke all on function public.metro_catalog(text,text,int) from public, anon, authenticated;
grant execute on function public.metro_catalog(text,text,int), metro_private.catalog(text,text,int) to anon, authenticated;

create or replace function public.metro_item(p_id text) returns text
language sql stable security invoker set search_path = '' as $$
  select metro_private.item(p_id);
$$;
revoke all on function public.metro_item(text) from public, anon, authenticated;
grant execute on function public.metro_item(text), metro_private.item(text) to anon, authenticated;

create or replace function public.metro_publish(p_meta jsonb,p_payload text) returns text
language sql security invoker set search_path = '' as $$
  select metro_private.publish(p_meta,p_payload);
$$;
revoke all on function public.metro_publish(jsonb,text) from public, anon, authenticated;
grant execute on function public.metro_publish(jsonb,text), metro_private.publish(jsonb,text) to authenticated;

create or replace function public.metro_react(p_id text,p_rating int,p_favorite boolean) returns boolean
language sql security invoker set search_path = '' as $$
  select metro_private.react(p_id,p_rating,p_favorite);
$$;
revoke all on function public.metro_react(text,int,boolean) from public, anon, authenticated;
grant execute on function public.metro_react(text,int,boolean), metro_private.react(text,int,boolean) to authenticated;

create or replace function public.metro_flag(p_id text,p_reason text) returns boolean
language sql security invoker set search_path = '' as $$
  select metro_private.flag(p_id,p_reason);
$$;
revoke all on function public.metro_flag(text,text) from public, anon, authenticated;
grant execute on function public.metro_flag(text,text), metro_private.flag(text,text) to authenticated;

create or replace function public.metro_unlist(p_id text) returns boolean
language sql security invoker set search_path = '' as $$
  select metro_private.unlist(p_id);
$$;
revoke all on function public.metro_unlist(text) from public, anon, authenticated;
grant execute on function public.metro_unlist(text), metro_private.unlist(text) to authenticated;

create or replace function public.metro_result(p_data jsonb,p_name text) returns boolean
language sql security invoker set search_path = '' as $$
  select metro_private.result(p_data,p_name);
$$;
revoke all on function public.metro_result(jsonb,text) from public, anon, authenticated;
grant execute on function public.metro_result(jsonb,text), metro_private.result(jsonb,text) to authenticated;

create or replace function public.metro_map(p_data jsonb) returns boolean
language sql security invoker set search_path = '' as $$
  select metro_private.map(p_data);
$$;
revoke all on function public.metro_map(jsonb) from public, anon, authenticated;
grant execute on function public.metro_map(jsonb), metro_private.map(jsonb) to authenticated;

create or replace function public.increment_map_downloads(p_id text) returns void
language sql security invoker set search_path = '' as $$
  select metro_private.increment(p_id);
$$;
revoke all on function public.increment_map_downloads(text) from public, anon, authenticated;
grant execute on function public.increment_map_downloads(text), metro_private.increment(text) to anon, authenticated;

commit;
