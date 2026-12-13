-- GOTI core schema
-- Migration 0001: types, tables, constraints, indexes, timestamps.
-- Spatial columns live in 20261211000300_spatial.sql so the core can be tested on PostgreSQL
-- without PostGIS. Row Level Security is in 20261211000200_rls.sql.
--
-- Conventions
--   * Every user-owned row carries user_id and cascades from public.profiles.
--   * Client-created rows (activities, routes, goals) use client-generated UUIDs so that
--     retried uploads are idempotent (INSERT ... ON CONFLICT (id)).
--   * client_updated_at drives last-writer-wins for editable metadata; updated_at is the
--     server clock and drives incremental pulls.
--   * deleted_at is a tombstone so other devices learn about deletions.

create schema if not exists private;

-- ---------------------------------------------------------------------------
-- Types
-- ---------------------------------------------------------------------------
create type public.activity_type as enum ('ride', 'e_bike_ride', 'run', 'walk', 'hike');
create type public.visibility as enum ('public', 'followers', 'private');
create type public.distance_unit as enum ('metric', 'imperial');
create type public.upload_state as enum ('incomplete', 'complete');
create type public.point_status as enum (
  'accepted',
  'rejected_accuracy',
  'rejected_jump',
  'rejected_duplicate',
  'rejected_invalid',
  'rejected_stale',
  'paused'
);
create type public.goal_type as enum ('distance', 'ride_count', 'longest_ride', 'elevation');
create type public.goal_period as enum ('week', 'month', 'year', 'once');
create type public.follow_status as enum ('pending', 'accepted');
create type public.notification_type as enum ('follow', 'follow_request', 'like', 'comment', 'achievement');
create type public.route_source as enum ('planned', 'imported', 'from_activity');
create type public.report_reason as enum ('spam', 'harassment', 'inappropriate', 'fake_activity', 'other');

-- ---------------------------------------------------------------------------
-- Shared trigger: server-side updated_at
-- ---------------------------------------------------------------------------
create or replace function private.set_updated_at()
returns trigger
language plpgsql
set search_path = ''
as $$
begin
  new.updated_at := clock_timestamp();
  return new;
end;
$$;

-- ---------------------------------------------------------------------------
-- Profiles & settings
-- ---------------------------------------------------------------------------
create table public.profiles (
  id            uuid primary key references auth.users (id) on delete cascade,
  username      text unique
                check (username ~ '^[a-z0-9_]{3,30}$'),
  display_name  text not null default ''
                check (char_length(display_name) <= 60),
  bio           text check (char_length(bio) <= 300),
  city          text check (char_length(city) <= 80),
  avatar_path   text check (char_length(avatar_path) <= 300),
  created_at    timestamptz not null default now(),
  updated_at    timestamptz not null default now()
);

create table public.user_settings (
  user_id                     uuid primary key references public.profiles (id) on delete cascade,
  distance_unit               public.distance_unit not null default 'metric',
  -- Privacy-first default: new activities are visible to approved followers only.
  default_activity_visibility public.visibility not null default 'followers',
  -- Trim the first/last N metres of every shared route (applied server-side at finalize).
  hide_start_end              boolean not null default true,
  start_end_trim_m            integer not null default 200
                              check (start_end_trim_m between 0 and 1000),
  -- When false, new followers arrive as 'pending' and must be approved.
  auto_accept_followers       boolean not null default true,
  updated_at                  timestamptz not null default now()
);

create table public.privacy_zones (
  id          uuid primary key default gen_random_uuid(),
  user_id     uuid not null references public.profiles (id) on delete cascade,
  label       text not null default '' check (char_length(label) <= 60),
  latitude    double precision not null check (latitude between -90 and 90),
  longitude   double precision not null check (longitude between -180 and 180),
  radius_m    integer not null default 300 check (radius_m between 100 and 2000),
  created_at  timestamptz not null default now()
);
create index privacy_zones_user_idx on public.privacy_zones (user_id);

-- ---------------------------------------------------------------------------
-- Activities
-- ---------------------------------------------------------------------------
create table public.activities (
  id                 uuid primary key,                      -- generated on the device
  user_id            uuid not null references public.profiles (id) on delete cascade,
  title              text not null check (char_length(title) between 1 and 120),
  description        text check (char_length(description) <= 5000),
  activity_type      public.activity_type not null default 'ride',
  source             text not null default 'recorded'
                     check (source in ('recorded', 'imported_gpx')),
  start_time         timestamptz not null,
  end_time           timestamptz not null,
  elapsed_time_s     integer not null check (elapsed_time_s >= 0),
  moving_time_s      integer not null check (moving_time_s >= 0),
  distance_m         double precision not null default 0 check (distance_m >= 0),
  average_speed_mps  double precision not null default 0 check (average_speed_mps >= 0),
  max_speed_mps      double precision not null default 0 check (max_speed_mps >= 0),
  elevation_gain_m   double precision not null default 0 check (elevation_gain_m >= 0),
  calories_estimate  integer check (calories_estimate >= 0),   -- always an estimate
  visibility         public.visibility not null default 'followers',
  upload_state       public.upload_state not null default 'incomplete',
  point_count        integer not null default 0 check (point_count >= 0),
  client_updated_at  timestamptz not null,
  created_at         timestamptz not null default now(),
  updated_at         timestamptz not null default now(),
  deleted_at         timestamptz,
  constraint activities_time_order check (end_time >= start_time),
  constraint activities_moving_le_elapsed check (moving_time_s <= elapsed_time_s),
  -- Lets child tables use a composite FK that proves the row belongs to the same user.
  constraint activities_id_user_unique unique (id, user_id)
);

create index activities_user_start_idx on public.activities (user_id, start_time desc);
create index activities_user_sync_idx on public.activities (user_id, updated_at, id);
create index activities_feed_idx on public.activities (start_time desc)
  where upload_state = 'complete' and deleted_at is null and visibility <> 'private';

-- Full-resolution GPS observations. Owner-only, never exposed through social queries.
create table public.activity_points (
  activity_id          uuid not null,
  user_id              uuid not null,
  seq                  integer not null check (seq >= 0),
  recorded_at          timestamptz not null,
  latitude             double precision not null check (latitude between -90 and 90),
  longitude            double precision not null check (longitude between -180 and 180),
  altitude             double precision,
  horizontal_accuracy  real check (horizontal_accuracy >= 0),
  vertical_accuracy    real check (vertical_accuracy >= 0),
  speed                real check (speed >= 0),
  processing_status    public.point_status not null,
  segment              integer not null default 0 check (segment >= 0),
  primary key (activity_id, seq),
  foreign key (activity_id, user_id)
    references public.activities (id, user_id) on delete cascade
);

-- One row per activity: GPS quality + derived figures used for records.
create table public.activity_statistics (
  activity_id          uuid primary key,
  user_id              uuid not null,
  accepted_points      integer not null default 0 check (accepted_points >= 0),
  rejected_points      integer not null default 0 check (rejected_points >= 0),
  rejected_by_reason   jsonb not null default '{}'::jsonb,
  accuracy_p50_m       real,
  accuracy_p95_m       real,
  interruptions        integer not null default 0 check (interruptions >= 0),
  longest_gap_s        integer not null default 0 check (longest_gap_s >= 0),
  best_efforts         jsonb not null default '{}'::jsonb,  -- {"400": secs, "1000": secs, ...}
  algorithm_version    integer not null default 1,
  updated_at           timestamptz not null default now(),
  foreign key (activity_id, user_id)
    references public.activities (id, user_id) on delete cascade
);

create table public.activity_photos (
  id            uuid primary key default gen_random_uuid(),
  activity_id   uuid not null,
  user_id       uuid not null,
  storage_path  text not null unique check (char_length(storage_path) <= 300),
  caption       text check (char_length(caption) <= 300),
  width         integer check (width > 0),
  height        integer check (height > 0),
  created_at    timestamptz not null default now(),
  foreign key (activity_id, user_id)
    references public.activities (id, user_id) on delete cascade
);
create index activity_photos_activity_idx on public.activity_photos (activity_id);

-- ---------------------------------------------------------------------------
-- Routes
-- ---------------------------------------------------------------------------
create table public.routes (
  id                 uuid primary key,                      -- generated on the device
  user_id            uuid not null references public.profiles (id) on delete cascade,
  name               text not null check (char_length(name) between 1 and 120),
  description        text check (char_length(description) <= 2000),
  source             public.route_source not null default 'planned',
  distance_m         double precision not null default 0 check (distance_m >= 0),
  elevation_gain_m   double precision not null default 0 check (elevation_gain_m >= 0),
  elevation_loss_m   double precision not null default 0 check (elevation_loss_m >= 0),
  difficulty         text check (difficulty in ('easy', 'moderate', 'hard', 'expert')),
  visibility         public.visibility not null default 'private',
  client_updated_at  timestamptz not null,
  created_at         timestamptz not null default now(),
  updated_at         timestamptz not null default now(),
  deleted_at         timestamptz,
  constraint routes_id_user_unique unique (id, user_id)
);
create index routes_user_idx on public.routes (user_id, updated_at, id);

create table public.route_points (
  route_id    uuid not null,
  user_id     uuid not null,
  seq         integer not null check (seq >= 0),
  latitude    double precision not null check (latitude between -90 and 90),
  longitude   double precision not null check (longitude between -180 and 180),
  elevation   double precision,
  primary key (route_id, seq),
  foreign key (route_id, user_id)
    references public.routes (id, user_id) on delete cascade
);

-- ---------------------------------------------------------------------------
-- Goals & achievements
-- ---------------------------------------------------------------------------
create table public.goals (
  id                 uuid primary key,                      -- generated on the device
  user_id            uuid not null references public.profiles (id) on delete cascade,
  goal_type          public.goal_type not null,
  period             public.goal_period not null,
  target_value       double precision not null check (target_value > 0),
  activity_type      public.activity_type,                  -- null = all types
  starts_on          date not null,
  ends_on            date,
  archived_at        timestamptz,
  client_updated_at  timestamptz not null,
  created_at         timestamptz not null default now(),
  updated_at         timestamptz not null default now(),
  constraint goals_dates check (ends_on is null or ends_on >= starts_on)
);
create index goals_user_idx on public.goals (user_id, updated_at, id);

-- Achievements are derived from activity data. period_key distinguishes repeatable ones
-- (e.g. '2026-W50' for a weekly goal met) and is '' for one-off achievements.
create table public.achievements (
  id               uuid primary key default gen_random_uuid(),
  user_id          uuid not null references public.profiles (id) on delete cascade,
  achievement_key  text not null check (achievement_key ~ '^[a-z0-9_]{3,60}$'),
  period_key       text not null default '' check (char_length(period_key) <= 20),
  activity_id      uuid references public.activities (id) on delete set null,
  value            double precision,
  achieved_at      timestamptz not null,
  created_at       timestamptz not null default now(),
  unique (user_id, achievement_key, period_key)
);

-- ---------------------------------------------------------------------------
-- Social graph
-- ---------------------------------------------------------------------------
create table public.followers (
  follower_id  uuid not null references public.profiles (id) on delete cascade,
  followee_id  uuid not null references public.profiles (id) on delete cascade,
  status       public.follow_status not null default 'pending',
  created_at   timestamptz not null default now(),
  primary key (follower_id, followee_id),
  constraint followers_not_self check (follower_id <> followee_id)
);
create index followers_followee_idx on public.followers (followee_id, status);

create table public.blocked_users (
  blocker_id  uuid not null references public.profiles (id) on delete cascade,
  blocked_id  uuid not null references public.profiles (id) on delete cascade,
  created_at  timestamptz not null default now(),
  primary key (blocker_id, blocked_id),
  constraint blocked_users_not_self check (blocker_id <> blocked_id)
);
create index blocked_users_blocked_idx on public.blocked_users (blocked_id);

create table public.activity_likes (
  activity_id  uuid not null references public.activities (id) on delete cascade,
  user_id      uuid not null references public.profiles (id) on delete cascade,
  created_at   timestamptz not null default now(),
  primary key (activity_id, user_id)
);
create index activity_likes_user_idx on public.activity_likes (user_id);

create table public.activity_comments (
  id           uuid primary key default gen_random_uuid(),
  activity_id  uuid not null references public.activities (id) on delete cascade,
  user_id      uuid not null references public.profiles (id) on delete cascade,
  body         text not null check (char_length(btrim(body)) between 1 and 1000),
  created_at   timestamptz not null default now(),
  updated_at   timestamptz not null default now(),
  deleted_at   timestamptz
);
create index activity_comments_activity_idx on public.activity_comments (activity_id, created_at);

create table public.notifications (
  id            uuid primary key default gen_random_uuid(),
  recipient_id  uuid not null references public.profiles (id) on delete cascade,
  actor_id      uuid references public.profiles (id) on delete cascade,
  type          public.notification_type not null,
  activity_id   uuid references public.activities (id) on delete cascade,
  comment_id    uuid references public.activity_comments (id) on delete cascade,
  created_at    timestamptz not null default now(),
  read_at       timestamptz
);
create index notifications_recipient_idx on public.notifications (recipient_id, created_at desc);

create table public.content_reports (
  id              uuid primary key default gen_random_uuid(),
  reporter_id     uuid not null references public.profiles (id) on delete cascade,
  target_user_id  uuid references public.profiles (id) on delete set null,
  activity_id     uuid references public.activities (id) on delete set null,
  comment_id      uuid references public.activity_comments (id) on delete set null,
  reason          public.report_reason not null,
  details         text check (char_length(details) <= 1000),
  created_at      timestamptz not null default now(),
  constraint content_reports_has_target
    check (num_nonnulls(target_user_id, activity_id, comment_id) >= 1)
);

-- ---------------------------------------------------------------------------
-- updated_at triggers
-- ---------------------------------------------------------------------------
create trigger profiles_updated_at before update on public.profiles
  for each row execute function private.set_updated_at();
create trigger user_settings_updated_at before update on public.user_settings
  for each row execute function private.set_updated_at();
create trigger activity_comments_updated_at before update on public.activity_comments
  for each row execute function private.set_updated_at();
create trigger activity_statistics_updated_at before update on public.activity_statistics
  for each row execute function private.set_updated_at();

-- ---------------------------------------------------------------------------
-- New auth user -> profile + settings
-- ---------------------------------------------------------------------------
create or replace function private.handle_new_user()
returns trigger
language plpgsql
security definer
set search_path = ''
as $$
begin
  insert into public.profiles (id, display_name)
  values (
    new.id,
    left(coalesce(nullif(btrim(new.raw_user_meta_data ->> 'display_name'), ''), ''), 60)
  );
  insert into public.user_settings (user_id) values (new.id);
  return new;
end;
$$;

create trigger on_auth_user_created
  after insert on auth.users
  for each row execute function private.handle_new_user();

-- ---------------------------------------------------------------------------
-- Activities: write rules
--   * user_id and id are immutable.
--   * upload_state can only become 'complete' inside private.finalize_activity_upload()
--     (Phase 2), which sets the transaction-local flag goti.finalizing = 'on'.
--   * Stale writes (older client_updated_at) are ignored: last writer wins.
--   * updated_at is always the server clock.
-- ---------------------------------------------------------------------------
create or replace function private.activities_before_write()
returns trigger
language plpgsql
set search_path = ''
as $$
declare
  finalizing boolean := coalesce(current_setting('goti.finalizing', true), '') = 'on';
begin
  if tg_op = 'INSERT' then
    if not finalizing then
      new.upload_state := 'incomplete';
    end if;
    new.created_at := clock_timestamp();
    new.updated_at := clock_timestamp();
    return new;
  end if;

  -- UPDATE
  if new.id <> old.id or new.user_id <> old.user_id then
    raise exception 'activity id and owner are immutable' using errcode = '42501';
  end if;

  if not finalizing then
    new.upload_state := old.upload_state;
    if new.client_updated_at < old.client_updated_at then
      return old;  -- stale write from another device: keep the newer server row
    end if;
  end if;

  new.created_at := old.created_at;
  new.updated_at := clock_timestamp();
  return new;
end;
$$;

create trigger activities_before_write
  before insert or update on public.activities
  for each row execute function private.activities_before_write();

-- Same last-writer-wins rule for routes and goals (this trigger also owns updated_at, so a
-- stale write leaves the row completely untouched).
create or replace function private.lww_before_update()
returns trigger
language plpgsql
set search_path = ''
as $$
begin
  if new.id <> old.id or new.user_id <> old.user_id then
    raise exception 'id and owner are immutable' using errcode = '42501';
  end if;
  if new.client_updated_at < old.client_updated_at then
    return old;
  end if;
  new.created_at := old.created_at;
  new.updated_at := clock_timestamp();
  return new;
end;
$$;

create trigger routes_lww before update on public.routes
  for each row execute function private.lww_before_update();
create trigger goals_lww before update on public.goals
  for each row execute function private.lww_before_update();
