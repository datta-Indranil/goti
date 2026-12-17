-- Phase 5: fixes the start/end trimming of shared routes and lets owners rebuild their
-- shared routes after changing privacy settings. Requires PostGIS.
--
-- The Phase 2 version cut a fraction of the *geodesic* length along the line measured
-- in degrees, where a degree of longitude is shorter than one of latitude. A ride that
-- started eastwards at 60°N had only 125 m of its start hidden instead of 200 m
-- (supabase/tests/spatial_privacy.test.sql). Now the line is cut at the first and last
-- recorded points at least `start_end_trim_m` metres along the ground from each end,
-- which never hides less than promised. It also now refuses callers other than the
-- owner, who before could rebuild (not read) someone else's shared line. Privacy zones get a 5 m margin, because a
-- buffered circle is drawn as a polygon slightly inside the true circle.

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
  -- Called by the upload finish step as the signed-in user: only the owner may rebuild.
  -- (Runs as definer to read user_settings and privacy_zones without extra policies.)
  if v_user is null or v_user is distinct from (select auth.uid()) then
    raise exception 'not your activity' using errcode = '42501';
  end if;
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
    -- Distance along the ground from the start to every recorded point.
    with pts as (
      select (d).path[1] as i, (d).geom as g
      from (select extensions.st_dumppoints(v_line) as d) s
    ), steps as (
      select i, g,
             coalesce(extensions.st_distance(
               (lag(g) over (order by i))::extensions.geography,
               g::extensions.geography), 0) as step
      from pts
    ), along as (
      select i, g, sum(step) over (order by i) as m, sum(step) over () as total
      from steps
    )
    select extensions.st_makeline(g order by i), max(total)
      into v_line, v_len
    from along
    where m >= v_trim and m <= total - v_trim;

    if v_line is null or extensions.st_npoints(v_line) < 2 then
      -- Too short to share anything without revealing the endpoints.
      update public.activities set route_geometry = null where id = p_activity_id;
      return;
    end if;
  end if;

  select coalesce(
           extensions.st_difference(
             v_line,
             extensions.st_union(
               extensions.st_buffer(
                 extensions.st_setsrid(extensions.st_makepoint(z.longitude, z.latitude), 4326)
                   ::extensions.geography,
                 z.radius_m + 5
               )::extensions.geometry
             )
           ),
           v_line)
    into v_line
  from public.privacy_zones z
  where z.user_id = v_user;

  update public.activities
     set route_geometry = case
           when v_line is null or extensions.st_isempty(v_line) then null
           else extensions.st_simplifypreservetopology(v_line, 0.00005)::extensions.geography
         end
   where id = p_activity_id;
end;
$$;

revoke all on function private.build_shared_geometry(uuid) from public;
grant execute on function private.build_shared_geometry(uuid) to authenticated;

-- Rebuilds the shared line of every finished ride of the caller, after they change
-- privacy zones or the start/end setting. Returns how many rides were rebuilt.
create or replace function public.rebuild_my_shared_routes()
returns integer
language plpgsql
security invoker
set search_path = ''
as $$
declare
  r record;
  n integer := 0;
begin
  if (select auth.uid()) is null then
    raise exception 'sign in required' using errcode = '42501';
  end if;
  for r in
    select a.id from public.activities a
    where a.user_id = (select auth.uid())
      and a.upload_state = 'complete'
      and a.deleted_at is null
  loop
    perform private.build_shared_geometry(r.id);
    n := n + 1;
  end loop;
  return n;
end;
$$;

revoke all on function public.rebuild_my_shared_routes() from public, anon;
grant execute on function public.rebuild_my_shared_routes() to authenticated;
