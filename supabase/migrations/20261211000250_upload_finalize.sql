-- GOTI: completing an activity upload (Phase 2).
--
-- Upload protocol (docs/OFFLINE_SYNC.md §2):
--   1. client upserts the activities row      (upload_state stays 'incomplete')
--   2. client upserts activity_points chunks  (ON CONFLICT DO NOTHING)
--   3. client calls finalize_activity_upload(id, expected_point_count)
-- Every step is idempotent; a retry after any failure is safe.

-- Builds the shareable, privacy-trimmed route. Replaced by the PostGIS
-- implementation in 20261211000310_route_geometry_spatial.sql; this stub keeps
-- the core schema usable (and testable) on PostgreSQL without PostGIS.
create or replace function private.build_shared_geometry(p_activity_id uuid)
returns void
language plpgsql
security definer
set search_path = ''
as $$
begin
  return;
end;
$$;

-- SECURITY INVOKER: Row Level Security applies, so a user can only count and
-- complete their own activity.
create or replace function public.finalize_activity_upload(
  p_activity_id uuid,
  p_expected_points integer
)
returns public.activities
language plpgsql
security invoker
set search_path = ''
as $$
declare
  v_count integer;
  v_row public.activities;
begin
  select count(*) into v_count
  from public.activity_points
  where activity_id = p_activity_id
    and user_id = (select auth.uid());

  if v_count <> p_expected_points then
    raise exception 'incomplete upload: % of % points received', v_count, p_expected_points
      using errcode = 'P0409';
  end if;

  perform set_config('goti.finalizing', 'on', true);
  update public.activities
     set upload_state = 'complete',
         point_count = v_count
   where id = p_activity_id
     and user_id = (select auth.uid())
  returning * into v_row;
  perform set_config('goti.finalizing', '', true);

  if v_row.id is null then
    raise exception 'activity not found' using errcode = 'P0002';
  end if;

  perform private.build_shared_geometry(p_activity_id);
  return v_row;
end;
$$;

revoke all on function public.finalize_activity_upload(uuid, integer) from public, anon;
grant execute on function public.finalize_activity_upload(uuid, integer) to authenticated;
grant execute on function private.build_shared_geometry(uuid) to authenticated;
