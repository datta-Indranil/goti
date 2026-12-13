-- Phase 3: deletes are tombstones, so every device of the owner learns about them
-- through the incremental pull (docs/OFFLINE_SYNC.md §4). Points, statistics and photo
-- rows go immediately, so a tombstone costs almost no storage; the row itself is purged
-- later (private.purge_tombstones).

alter table public.goals add column deleted_at timestamptz;

-- Owner-only (RLS applies: SECURITY INVOKER). Idempotent: deleting an activity that is
-- already deleted, missing, or someone else's does nothing and reveals nothing.
create or replace function public.delete_activity(p_activity_id uuid)
returns void
language plpgsql
security invoker
set search_path = ''
as $$
begin
  update public.activities
     set deleted_at = coalesce(deleted_at, now()),
         client_updated_at = greatest(client_updated_at, now())
   where id = p_activity_id
     and user_id = (select auth.uid());
  if not found then
    return;
  end if;
  delete from public.activity_points where activity_id = p_activity_id;
  delete from public.activity_statistics where activity_id = p_activity_id;
  delete from public.activity_photos where activity_id = p_activity_id;
end;
$$;

revoke all on function public.delete_activity(uuid) from public, anon;
grant execute on function public.delete_activity(uuid) to authenticated;

-- A tombstone stays deleted: a late upsert or metadata edit from another device can't
-- bring it back.
create or replace function private.keep_tombstone()
returns trigger
language plpgsql
set search_path = ''
as $$
begin
  if old.deleted_at is not null then
    new.deleted_at := old.deleted_at;
  end if;
  return new;
end;
$$;

create trigger activities_keep_tombstone
  before update on public.activities
  for each row execute function private.keep_tombstone();
create trigger goals_keep_tombstone
  before update on public.goals
  for each row execute function private.keep_tombstone();

-- Hard-deletes tombstones older than [older_than]. Not callable by clients. Schedule it
-- with pg_cron if desired (docs/DATABASE.md §8). A device offline for longer than this
-- won't learn about deletions made meanwhile.
create or replace function private.purge_tombstones(older_than interval default '90 days')
returns integer
language plpgsql
set search_path = ''
as $$
declare
  n integer;
  g integer;
begin
  delete from public.activities where deleted_at < now() - older_than;
  get diagnostics n = row_count;
  delete from public.goals where deleted_at < now() - older_than;
  get diagnostics g = row_count;
  return n + g;
end;
$$;
revoke all on function private.purge_tombstones(interval) from public, anon, authenticated;
