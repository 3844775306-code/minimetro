-- Shared web-only budget across edge workers. Three counters, no request or identity data.
create table public.railweft_web_quota (
  category text primary key check (category in ('mail','auth','profile')),
  start_minute timestamptz not null,
  uses integer not null check (uses between 1 and 1000)
);
alter table public.railweft_web_quota enable row level security;
revoke all on public.railweft_web_quota from public, anon, authenticated;
grant select, insert, update on public.railweft_web_quota to service_role;
create policy server_only on public.railweft_web_quota to service_role
  using (true) with check (true);

create function public.railweft_web_admit(category_name text)
returns boolean language plpgsql security invoker set search_path = '' as $$
declare
  stamp timestamptz := date_trunc('minute', statement_timestamp());
  budget integer := case category_name when 'mail' then 10 when 'auth' then 72 when 'profile' then 180 else 0 end;
begin
  if budget = 0 then return false; end if;
  insert into public.railweft_web_quota as q(category, start_minute, uses)
    values (category_name, stamp, 1)
    on conflict (category) do update set
      uses = case when q.start_minute < stamp then 1 else q.uses + 1 end,
      start_minute = greatest(stamp, q.start_minute)
    where q.start_minute < stamp or q.uses < budget;
  return found;
end;
$$;
revoke all on function public.railweft_web_admit(text) from public, anon, authenticated;
grant execute on function public.railweft_web_admit(text) to service_role;
