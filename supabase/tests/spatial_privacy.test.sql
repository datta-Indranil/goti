-- What other people can see of a route: start/end trimming and privacy zones, measured
-- on the ground (geodesic metres). Requires PostGIS.
begin;
\ir 00_helpers.sql

select tests.create_user('sam');
select tests.create_user('fay');

-- Uploads a ride for `who` along the given (lat, lon) points (accepted), then finalizes.
create function pg_temp.ride(who text, id uuid, pts double precision[][]) returns void
language plpgsql as $$
declare n int := array_length(pts, 1);
begin
  perform tests.authenticate(who);
  insert into public.activities
    (id, user_id, title, start_time, end_time, elapsed_time_s, moving_time_s, distance_m,
     visibility, point_count, client_updated_at)
  values (id, tests.uid(who), 'Ride', '2026-12-18 06:00+06', '2026-12-18 07:00+06',
          3600, 3600, 1000, 'public', n, now());
  insert into public.activity_points
    (activity_id, user_id, seq, recorded_at, latitude, longitude, processing_status)
  select id, tests.uid(who), i - 1, '2026-12-18 06:00+06'::timestamptz + make_interval(secs => i),
         pts[i][1], pts[i][2], 'accepted'
  from generate_series(1, n) i;
  perform public.finalize_activity_upload(id, n);
end $$;

-- Points every 10 m: `east_m` metres east, then `north_m` metres north, from (lat0, lon0).
create function pg_temp.path(lat0 double precision, lon0 double precision,
                             east_m int, north_m int) returns double precision[][]
language sql as $$
  select array_agg(p order by k) from (
    select k, array[lat0, lon0 + (k * 10) / (111195.0 * cos(radians(lat0)))] as p
      from generate_series(0, east_m / 10) k
    union all
    select east_m / 10 + k, array[lat0 + (k * 10) / 111195.0,
                                  lon0 + east_m / (111195.0 * cos(radians(lat0)))]
      from generate_series(1, north_m / 10) k
  ) s
$$;

create function pg_temp.pt(lat double precision, lon double precision)
returns extensions.geography language sql as $$
  select extensions.st_setsrid(extensions.st_makepoint(lon, lat), 4326)::extensions.geography
$$;

set local role authenticated;
select tests.authenticate('sam');
update public.user_settings set hide_start_end = true, start_end_trim_m = 200
 where user_id = tests.uid('sam');

-- 1. Straight ride in Dhaka: 200 m hidden at each end.
select pg_temp.ride('sam', '00000000-0000-7000-8000-0000000005a1', pg_temp.path(23.78, 90.41, 2000, 0));
select tests.eq(
  (select extensions.st_distance(route_geometry, pg_temp.pt(23.78, 90.41)) >= 199
     from public.activities where id = '00000000-0000-7000-8000-0000000005a1'),
  true, 'Dhaka: nothing shared within 200 m of the start');
select tests.eq(
  (select round(extensions.st_length(route_geometry))::int between 1590 and 1610
     from public.activities where id = '00000000-0000-7000-8000-0000000005a1'),
  true, 'Dhaka: 2 km ride shares about 1.6 km');

-- 2. East then north at 60°N, where a degree of longitude is half a degree of latitude.
select pg_temp.ride('sam', '00000000-0000-7000-8000-0000000005a2', pg_temp.path(60.0, 10.0, 1000, 3000));
select tests.eq(
  (select extensions.st_distance(route_geometry, pg_temp.pt(60.0, 10.0)) >= 199
     from public.activities where id = '00000000-0000-7000-8000-0000000005a2'),
  true, '60°N, east then north: nothing shared within 200 m of the start');

-- 3. A ride shorter than both trims shares nothing.
select pg_temp.ride('sam', '00000000-0000-7000-8000-0000000005a3', pg_temp.path(23.78, 90.41, 350, 0));
select tests.eq(
  (select route_geometry is null from public.activities
    where id = '00000000-0000-7000-8000-0000000005a3'),
  true, 'a 350 m ride shares no line');

-- 4. A privacy zone in the middle of a ride cuts it out completely.
insert into public.privacy_zones (user_id, label, latitude, longitude, radius_m)
values (tests.uid('sam'), 'Home', 23.78 + 1500 / 111195.0, 90.41, 300);
select pg_temp.ride('sam', '00000000-0000-7000-8000-0000000005a4', pg_temp.path(23.78, 90.41, 0, 3000));
select tests.eq(
  (select extensions.st_distance(route_geometry, pg_temp.pt(23.78 + 1500 / 111195.0, 90.41)) >= 300
     from public.activities where id = '00000000-0000-7000-8000-0000000005a4'),
  true, 'no shared point inside the 300 m privacy zone');
select tests.eq(
  (select extensions.geometrytype(route_geometry::extensions.geometry)
     from public.activities where id = '00000000-0000-7000-8000-0000000005a4'),
  'MULTILINESTRING', 'the line is split around the zone');

-- 5. A zone added later applies to earlier rides once they are rebuilt.
insert into public.privacy_zones (user_id, label, latitude, longitude, radius_m)
values (tests.uid('sam'), 'Work', 23.78, 90.41 + 1000 / (111195.0 * cos(radians(23.78))), 200);
select tests.eq(public.rebuild_my_shared_routes() >= 4, true, 'rebuild covers every finished ride');
select tests.eq(
  (select extensions.st_distance(route_geometry,
            pg_temp.pt(23.78, 90.41 + 1000 / (111195.0 * cos(radians(23.78))))) >= 200
     from public.activities where id = '00000000-0000-7000-8000-0000000005a1'),
  true, 'the new zone is cut out of an earlier ride');

-- 6. Switching trimming off shares the whole line.
update public.user_settings set hide_start_end = false where user_id = tests.uid('sam');
delete from public.privacy_zones where user_id = tests.uid('sam');
select public.rebuild_my_shared_routes();
select tests.eq(
  (select extensions.st_distance(route_geometry, pg_temp.pt(23.78, 90.41)) < 1
     from public.activities where id = '00000000-0000-7000-8000-0000000005a1'),
  true, 'without trimming the line starts at the start');
update public.user_settings set hide_start_end = true where user_id = tests.uid('sam');
select public.rebuild_my_shared_routes();

-- 7. Others see the shared line and never the raw points.
select tests.authenticate('fay');
select tests.eq((select count(*)::int from public.activities
                  where id = '00000000-0000-7000-8000-0000000005a1' and route_geometry is not null),
                1, 'another user can see the shared, trimmed line of a public ride');
select tests.eq((select count(*)::int from public.activity_points
                  where activity_id = '00000000-0000-7000-8000-0000000005a1'),
                0, 'another user can never read the recorded points');

select tests.throws($q$select private.build_shared_geometry('00000000-0000-7000-8000-0000000005a1')$q$,
                    '42501', 'nobody else can rebuild a ride''s shared line');

reset role;
set local role anon;
select tests.throws($q$select public.rebuild_my_shared_routes()$q$, '42501',
                    'anonymous callers cannot rebuild');
reset role;
rollback;
