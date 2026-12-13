-- GOTI spatial columns (requires PostGIS, available on every Supabase project).
--
-- route_geometry on activities is the SHAREABLE track: it is written only by
-- private.finalize_activity_upload() (Phase 2) after start/end trimming and privacy-zone
-- removal, and simplified for display. The full-resolution track exists only in
-- public.activity_points, which is owner-only.
--
-- NOT verified in the development sandbox (no PostGIS there). Verify with
-- `supabase db reset` + supabase/tests on a local Supabase stack before relying on it.

create extension if not exists postgis with schema extensions;

-- Generic geometry: removing privacy zones can split the line into several parts.
alter table public.activities
  add column route_geometry extensions.geography(Geometry, 4326);

alter table public.routes
  add column route_geometry extensions.geography(LineString, 4326);

create index activities_route_geometry_gix
  on public.activities using gist (route_geometry);

create index routes_route_geometry_gix
  on public.routes using gist (route_geometry);
