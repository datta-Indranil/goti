-- Phase 5: fixes the start/end trimming of shared routes, hides shared routes as soon as
-- privacy settings change, and rebuilds them in batches. Requires PostGIS.
--
-- The Phase 2 version cut a fraction of the *geodesic* length along the line measured
-- in degrees, where a degree of longitude is shorter than one of latitude. A ride that
-- started eastwards at 60°N had only 125 m of its start hidden instead of 200 m
-- (supabase/tests/spatial_privacy.test.sql). Now the line is cut at the first and last
-- recorded points at least `start_end_trim_m` metres along the ground from each end,
-- which never hides less than promised. Privacy zones get a 5 m margin, because a
-- buffered circle is drawn as a polygon slightly inside the true circle.
--
-- Adding a privacy zone must not leave older rides showing the place until they are
-- rebuilt, so any change to zones or to the start/end setting clears the shared line of
-- all the owner's rides at once and marks them stale; rebuild_my_shared_routes() then
-- redraws them a batch at a time (the app loops until nothing is left).

alter table public.activities
  add column if not exists shared_route_stale boolean not null default false;

create index if not exists activities_stale_routes_idx
  on public.activities (user_id) where shared_route_stale;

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
  -- Only reachable through finalize_activity_upload and rebuild_my_shared_routes, which
  -- act for the signed-in owner; checked again here.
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
    update public.activities set route_geometry = null, shared_route_stale = false
     where id = p_activity_id;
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
      update public.activities set route_geometry = null, shared_route_stale = false
       where id = p_activity_id;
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
         end,
         shared_route_stale = false
   where id = p_activity_id;
end;
$$;

-- Callers are SECURITY DEFINER functions; the API roles can't run it directly.
revoke all on function private.build_shared_geometry(uuid) from public, anon, authenticated;

-- ---------------------------------------------------------------------------
-- Privacy changes hide every shared line of the owner until it is rebuilt.
-- ---------------------------------------------------------------------------
create or replace function private.hide_shared_routes(p_user uuid)
returns void
language sql
security definer
set search_path = ''
as $$
  update public.activities
     set route_geometry = null,
         shared_route_stale = true
   where user_id = p_user
     and upload_state = 'complete'
     and deleted_at is null
     and not shared_route_stale;
$$;
revoke all on function private.hide_shared_routes(uuid) from public, anon, authenticated;

create or replace function private.privacy_zones_changed()
returns trigger
language plpgsql
security definer
set search_path = ''
as $$
begin
  perform private.hide_shared_routes(coalesce(new.user_id, old.user_id));
  if tg_op = 'UPDATE' and new.user_id <> old.user_id then
    perform private.hide_shared_routes(old.user_id);
  end if;
  return null;
end;
$$;

create trigger privacy_zones_hide_routes
  after insert or update or delete on public.privacy_zones
  for each row execute function private.privacy_zones_changed();

create or replace function private.trim_setting_changed()
returns trigger
language plpgsql
security definer
set search_path = ''
as $$
begin
  perform private.hide_shared_routes(new.user_id);
  return null;
end;
$$;

create trigger user_settings_hide_routes
  after update of hide_start_end, start_end_trim_m on public.user_settings
  for each row
  when (old.hide_start_end is distinct from new.hide_start_end
        or old.start_end_trim_m is distinct from new.start_end_trim_m)
  execute function private.trim_setting_changed();

-- Rebuilds up to p_limit of the caller's hidden (stale) rides. Returns how many are
-- still waiting; call again until it returns 0.
create or replace function public.rebuild_my_shared_routes(p_limit integer default 25)
returns integer
language plpgsql
security definer
set search_path = ''
as $$
declare
  v_me uuid := (select auth.uid());
  r record;
  v_left integer;
begin
  if v_me is null then
    raise exception 'sign in required' using errcode = '42501';
  end if;
  for r in
    select a.id from public.activities a
    where a.user_id = v_me and a.shared_route_stale
    order by a.start_time desc
    limit least(greatest(coalesce(p_limit, 25), 1), 100)
  loop
    perform private.build_shared_geometry(r.id);
  end loop;
  select count(*)::int into v_left
  from public.activities a
  where a.user_id = v_me and a.shared_route_stale;
  return v_left;
end;
$$;

revoke all on function public.rebuild_my_shared_routes(integer) from public, anon;
grant execute on function public.rebuild_my_shared_routes(integer) to authenticated;

-- ---------------------------------------------------------------------------
-- Shared lines as GeoJSON for drawing. Only the trimmed, zone-cut line, and only for
-- activities the caller may see (RLS). Thumbnails are simplified to about 300 steps
-- across the line's extent.
-- ---------------------------------------------------------------------------
create or replace function public.shared_routes(p_ids uuid[], p_thumbnail boolean default true)
returns table (id uuid, geojson text)
language sql
stable
security invoker
set search_path = ''
as $$
  select a.id,
         extensions.st_asgeojson(
           case when p_thumbnail then
             extensions.st_simplifypreservetopology(
               g,
               greatest(
                 sqrt(power(extensions.st_xmax(g) - extensions.st_xmin(g), 2)
                      + power(extensions.st_ymax(g) - extensions.st_ymin(g), 2)) / 300,
                 0.00005))
           else g end,
           5)
  from public.activities a
  cross join lateral (select a.route_geometry::extensions.geometry as g) geom
  where a.id = any (p_ids[1:50])
    and a.route_geometry is not null
    and a.upload_state = 'complete'
    and a.deleted_at is null;
$$;

revoke all on function public.shared_routes(uuid[], boolean) from public, anon;
grant execute on function public.shared_routes(uuid[], boolean) to authenticated;
