-- Phase 4: saved routes sync like activities and goals (tombstones), and road routing
-- goes through the `route` Edge Function with a per-user quota.

-- Climb is unknown for straight-line routes and files without elevation; 0 would claim
-- "flat", so unknown is stored as null.
alter table public.routes alter column elevation_gain_m drop not null;
alter table public.routes alter column elevation_loss_m drop not null;

-- Set by the device after all points are uploaded (the last write of an upload, which
-- also moves updated_at). Other devices only take a route whose points are all there.
alter table public.routes add column point_count integer check (point_count >= 2);

create trigger routes_keep_tombstone
  before update on public.routes
  for each row execute function private.keep_tombstone();

-- Requests to the routing engine, per user. Kept two days, for the quota only.
create table private.routing_requests (
  user_id      uuid not null references auth.users (id) on delete cascade,
  requested_at timestamptz not null default now()
);
create index routing_requests_user_time_idx
  on private.routing_requests (user_id, requested_at);

-- Called by the `route` Edge Function with the caller's own token, before it spends
-- the shared openrouteservice key: at most 20 routes a minute and 300 a day per user.
-- Raises P0429 when over the limit.
create or replace function public.take_routing_quota()
returns void
language plpgsql
security definer
set search_path = ''
as $$
declare
  uid uuid := (select auth.uid());
  last_minute integer;
  last_day integer;
begin
  if uid is null then
    raise exception 'sign in required' using errcode = '42501';
  end if;
  select count(*) filter (where requested_at > now() - interval '1 minute'),
         count(*)
    into last_minute, last_day
    from private.routing_requests
   where user_id = uid
     and requested_at > now() - interval '1 day';
  if last_minute >= 20 or last_day >= 300 then
    raise exception 'routing quota exceeded' using errcode = 'P0429';
  end if;
  insert into private.routing_requests (user_id) values (uid);
  delete from private.routing_requests
   where user_id = uid and requested_at < now() - interval '2 days';
end;
$$;

revoke all on function public.take_routing_quota() from public, anon;
grant execute on function public.take_routing_quota() to authenticated;
