-- GOTI: privacy-trimmed shareable route (requires PostGIS).
--
-- Called by public.finalize_activity_upload(). Builds the line from ACCEPTED
-- points only, then:
--   1. trims start_end_trim_m metres from both ends when hide_start_end is on,
--   2. removes every part inside the owner's privacy zones,
--   3. simplifies it (~5 m) for display.
-- The full-resolution track stays in activity_points, readable by the owner only.
--
-- NOT verified in the development sandbox (no PostGIS). Verify with a local
-- Supabase stack: supabase db reset && supabase/tests/run_against.sh …

create or replace function private.build_shared_geometry(p_activity_id uuid)
returns void
language plpgsql
security definer
set search_path = ''
as $$
declare
  v_user uuid;
  v_hide boolean;
  v_trim integer;
  v_line extensions.geometry;
  v_len double precision;
begin
  select a.user_id into v_user from public.activities a where a.id = p_activity_id;
  select s.hide_start_end, s.start_end_trim_m into v_hide, v_trim
  from public.user_settings s where s.user_id = v_user;

  select extensions.st_makeline(
           extensions.st_setsrid(extensions.st_makepoint(p.longitude, p.latitude), 4326)
           order by p.seq)
    into v_line
  from public.activity_points p
  where p.activity_id = p_activity_id and p.processing_status = 'accepted';

  if v_line is null or extensions.st_npoints(v_line) < 2 then
    update public.activities set route_geometry = null where id = p_activity_id;
    return;
  end if;

  if coalesce(v_hide, true) and coalesce(v_trim, 0) > 0 then
    v_len := extensions.st_length(v_line::extensions.geography);
    if v_len <= 2 * v_trim then
      -- Too short to share anything without revealing the endpoints.
      update public.activities set route_geometry = null where id = p_activity_id;
      return;
    end if;
    v_line := extensions.st_linesubstring(v_line, v_trim / v_len, 1 - v_trim / v_len);
  end if;

  select coalesce(
           extensions.st_difference(
             v_line,
             extensions.st_union(
               extensions.st_buffer(
                 extensions.st_setsrid(extensions.st_makepoint(z.longitude, z.latitude), 4326)
                   ::extensions.geography,
                 z.radius_m
               )::extensions.geometry
             )
           ),
           v_line)
    into v_line
  from public.privacy_zones z
  where z.user_id = v_user;

  update public.activities
     set route_geometry = case
           when extensions.st_isempty(v_line) then null
           else extensions.st_simplifypreservetopology(v_line, 0.00005)::extensions.geography
         end
   where id = p_activity_id;
end;
$$;

revoke all on function private.build_shared_geometry(uuid) from public;
grant execute on function private.build_shared_geometry(uuid) to authenticated;
