-- GOTI Row Level Security, privileges and social triggers.
--
-- Principles
--   * RLS is enabled on every table in public. The anon role gets no table access at all.
--   * Visibility (public / followers / private) is enforced here, never only in the UI.
--   * Blocking is symmetric: neither side can see the other's profile or content.
--   * Full-resolution GPS (activity_points) is owner-only. Shared activities expose only
--     summary figures and the privacy-trimmed route_geometry (see the spatial migration).
--   * Policies call auth.uid() through a scalar sub-select so Postgres evaluates it once per
--     statement instead of once per row.

-- ---------------------------------------------------------------------------
-- Privileges
-- ---------------------------------------------------------------------------
revoke all on all tables in schema public from anon;
grant select, insert, update, delete on all tables in schema public to authenticated;

-- Notifications: clients may only mark them read.
revoke update on public.notifications from authenticated;
grant update (read_at) on public.notifications to authenticated;
-- Notifications are created by triggers only.
revoke insert on public.notifications from authenticated;

grant usage on schema private to authenticated;

-- ---------------------------------------------------------------------------
-- Helper functions (schema private is not exposed by the Data API)
-- ---------------------------------------------------------------------------
create or replace function private.is_blocked_between(a uuid, b uuid)
returns boolean
language sql
stable
security definer
set search_path = ''
as $$
  select exists (
    select 1
    from public.blocked_users
    where (blocker_id = a and blocked_id = b)
       or (blocker_id = b and blocked_id = a)
  );
$$;

create or replace function private.is_accepted_follower(viewer uuid, owner uuid)
returns boolean
language sql
stable
security definer
set search_path = ''
as $$
  select exists (
    select 1
    from public.followers
    where follower_id = viewer
      and followee_id = owner
      and status = 'accepted'
  );
$$;

-- Can the current user see content owned by `owner` with visibility `vis`?
create or replace function private.can_view_content(owner uuid, vis public.visibility)
returns boolean
language sql
stable
security definer
set search_path = ''
as $$
  select case
    when (select auth.uid()) is null then false
    when owner = (select auth.uid()) then true
    when private.is_blocked_between(owner, (select auth.uid())) then false
    when vis = 'public' then true
    when vis = 'followers' then private.is_accepted_follower((select auth.uid()), owner)
    else false
  end;
$$;

revoke all on all functions in schema private from public;
grant execute on function private.is_blocked_between(uuid, uuid) to authenticated;
grant execute on function private.is_accepted_follower(uuid, uuid) to authenticated;
grant execute on function private.can_view_content(uuid, public.visibility) to authenticated;

-- ---------------------------------------------------------------------------
-- Enable RLS everywhere
-- ---------------------------------------------------------------------------
alter table public.profiles             enable row level security;
alter table public.user_settings        enable row level security;
alter table public.privacy_zones        enable row level security;
alter table public.activities           enable row level security;
alter table public.activity_points      enable row level security;
alter table public.activity_statistics  enable row level security;
alter table public.activity_photos      enable row level security;
alter table public.routes               enable row level security;
alter table public.route_points         enable row level security;
alter table public.goals                enable row level security;
alter table public.achievements         enable row level security;
alter table public.followers            enable row level security;
alter table public.blocked_users        enable row level security;
alter table public.activity_likes       enable row level security;
alter table public.activity_comments    enable row level security;
alter table public.notifications        enable row level security;
alter table public.content_reports      enable row level security;

-- ---------------------------------------------------------------------------
-- profiles: visible to signed-in users unless blocked; editable by owner.
-- Rows are created by the auth trigger and removed by cascade from auth.users.
-- ---------------------------------------------------------------------------
create policy profiles_select on public.profiles
  for select to authenticated
  using (
    id = (select auth.uid())
    or not private.is_blocked_between(id, (select auth.uid()))
  );

create policy profiles_update on public.profiles
  for update to authenticated
  using (id = (select auth.uid()))
  with check (id = (select auth.uid()));

-- ---------------------------------------------------------------------------
-- Owner-only tables
-- ---------------------------------------------------------------------------
create policy user_settings_select on public.user_settings
  for select to authenticated using (user_id = (select auth.uid()));
create policy user_settings_update on public.user_settings
  for update to authenticated
  using (user_id = (select auth.uid()))
  with check (user_id = (select auth.uid()));

create policy privacy_zones_all on public.privacy_zones
  for all to authenticated
  using (user_id = (select auth.uid()))
  with check (user_id = (select auth.uid()));

create policy activity_points_all on public.activity_points
  for all to authenticated
  using (user_id = (select auth.uid()))
  with check (user_id = (select auth.uid()));

create policy activity_statistics_all on public.activity_statistics
  for all to authenticated
  using (user_id = (select auth.uid()))
  with check (user_id = (select auth.uid()));

create policy goals_all on public.goals
  for all to authenticated
  using (user_id = (select auth.uid()))
  with check (user_id = (select auth.uid()));

create policy achievements_select on public.achievements
  for select to authenticated using (user_id = (select auth.uid()));
create policy achievements_insert on public.achievements
  for insert to authenticated with check (user_id = (select auth.uid()));
create policy achievements_delete on public.achievements
  for delete to authenticated using (user_id = (select auth.uid()));

-- ---------------------------------------------------------------------------
-- activities
-- Others see an activity only when its upload is complete, it is not deleted, and the
-- visibility rule allows it. Owners always see their own rows (including tombstones,
-- which other devices need for sync).
-- ---------------------------------------------------------------------------
create policy activities_select on public.activities
  for select to authenticated
  using (
    user_id = (select auth.uid())
    or (
      upload_state = 'complete'
      and deleted_at is null
      and private.can_view_content(user_id, visibility)
    )
  );

create policy activities_insert on public.activities
  for insert to authenticated
  with check (user_id = (select auth.uid()));

create policy activities_update on public.activities
  for update to authenticated
  using (user_id = (select auth.uid()))
  with check (user_id = (select auth.uid()));

create policy activities_delete on public.activities
  for delete to authenticated
  using (user_id = (select auth.uid()));

-- Photos follow the visibility of their activity (the sub-select is itself subject to
-- the activities policy above).
create policy activity_photos_select on public.activity_photos
  for select to authenticated
  using (
    user_id = (select auth.uid())
    or exists (select 1 from public.activities a where a.id = activity_id)
  );
create policy activity_photos_insert on public.activity_photos
  for insert to authenticated with check (user_id = (select auth.uid()));
create policy activity_photos_delete on public.activity_photos
  for delete to authenticated using (user_id = (select auth.uid()));

-- ---------------------------------------------------------------------------
-- routes
-- ---------------------------------------------------------------------------
create policy routes_select on public.routes
  for select to authenticated
  using (
    user_id = (select auth.uid())
    or (deleted_at is null and private.can_view_content(user_id, visibility))
  );
create policy routes_insert on public.routes
  for insert to authenticated with check (user_id = (select auth.uid()));
create policy routes_update on public.routes
  for update to authenticated
  using (user_id = (select auth.uid()))
  with check (user_id = (select auth.uid()));
create policy routes_delete on public.routes
  for delete to authenticated using (user_id = (select auth.uid()));

create policy route_points_select on public.route_points
  for select to authenticated
  using (
    user_id = (select auth.uid())
    or exists (select 1 from public.routes r where r.id = route_id)
  );
create policy route_points_write on public.route_points
  for insert to authenticated with check (user_id = (select auth.uid()));
create policy route_points_update on public.route_points
  for update to authenticated
  using (user_id = (select auth.uid()))
  with check (user_id = (select auth.uid()));
create policy route_points_delete on public.route_points
  for delete to authenticated using (user_id = (select auth.uid()));

-- ---------------------------------------------------------------------------
-- followers
-- ---------------------------------------------------------------------------
create policy followers_select on public.followers
  for select to authenticated
  using (
    follower_id = (select auth.uid())
    or followee_id = (select auth.uid())
    or (
      status = 'accepted'
      and not private.is_blocked_between(follower_id, (select auth.uid()))
      and not private.is_blocked_between(followee_id, (select auth.uid()))
    )
  );

create policy followers_insert on public.followers
  for insert to authenticated
  with check (
    follower_id = (select auth.uid())
    and not private.is_blocked_between(follower_id, followee_id)
  );

-- Only the person being followed can approve a pending request.
create policy followers_update on public.followers
  for update to authenticated
  using (followee_id = (select auth.uid()))
  with check (followee_id = (select auth.uid()));

-- Either side can end the relationship (unfollow / remove follower).
create policy followers_delete on public.followers
  for delete to authenticated
  using (follower_id = (select auth.uid()) or followee_id = (select auth.uid()));

create or replace function private.followers_before_insert()
returns trigger
language plpgsql
security definer
set search_path = ''
as $$
declare
  auto_accept boolean;
begin
  if private.is_blocked_between(new.follower_id, new.followee_id) then
    raise exception 'cannot follow this user' using errcode = '42501';
  end if;
  select s.auto_accept_followers into auto_accept
  from public.user_settings s
  where s.user_id = new.followee_id;
  new.status := case when coalesce(auto_accept, false) then 'accepted' else 'pending' end;
  new.created_at := clock_timestamp();
  return new;
end;
$$;

create trigger followers_before_insert
  before insert on public.followers
  for each row execute function private.followers_before_insert();

create or replace function private.followers_before_update()
returns trigger
language plpgsql
set search_path = ''
as $$
begin
  if new.follower_id <> old.follower_id
     or new.followee_id <> old.followee_id
     or new.created_at <> old.created_at
     or not (old.status = 'pending' and new.status = 'accepted') then
    raise exception 'only approving a pending follow request is allowed'
      using errcode = '42501';
  end if;
  return new;
end;
$$;

create trigger followers_before_update
  before update on public.followers
  for each row execute function private.followers_before_update();

-- ---------------------------------------------------------------------------
-- blocked_users: private to the blocker. Blocking removes follows in both directions.
-- ---------------------------------------------------------------------------
create policy blocked_users_select on public.blocked_users
  for select to authenticated using (blocker_id = (select auth.uid()));
create policy blocked_users_insert on public.blocked_users
  for insert to authenticated with check (blocker_id = (select auth.uid()));
create policy blocked_users_delete on public.blocked_users
  for delete to authenticated using (blocker_id = (select auth.uid()));

create or replace function private.blocked_users_after_insert()
returns trigger
language plpgsql
security definer
set search_path = ''
as $$
begin
  delete from public.followers
  where (follower_id = new.blocker_id and followee_id = new.blocked_id)
     or (follower_id = new.blocked_id and followee_id = new.blocker_id);
  return null;
end;
$$;

create trigger blocked_users_after_insert
  after insert on public.blocked_users
  for each row execute function private.blocked_users_after_insert();

-- ---------------------------------------------------------------------------
-- likes & comments: only on activities the user can see; never on your own (likes).
-- ---------------------------------------------------------------------------
create policy activity_likes_select on public.activity_likes
  for select to authenticated
  using (exists (select 1 from public.activities a where a.id = activity_id));

create policy activity_likes_insert on public.activity_likes
  for insert to authenticated
  with check (
    user_id = (select auth.uid())
    and exists (
      select 1 from public.activities a
      where a.id = activity_id and a.user_id <> (select auth.uid())
    )
  );

create policy activity_likes_delete on public.activity_likes
  for delete to authenticated using (user_id = (select auth.uid()));

create policy activity_comments_select on public.activity_comments
  for select to authenticated
  using (
    user_id = (select auth.uid())
    or (deleted_at is null
        and exists (select 1 from public.activities a where a.id = activity_id))
  );

create policy activity_comments_insert on public.activity_comments
  for insert to authenticated
  with check (
    user_id = (select auth.uid())
    and exists (select 1 from public.activities a where a.id = activity_id)
  );

create policy activity_comments_update on public.activity_comments
  for update to authenticated
  using (user_id = (select auth.uid()))
  with check (user_id = (select auth.uid()));

-- Authors can delete their comments; activity owners can moderate their own activities.
create policy activity_comments_delete on public.activity_comments
  for delete to authenticated
  using (
    user_id = (select auth.uid())
    or exists (
      select 1 from public.activities a
      where a.id = activity_id and a.user_id = (select auth.uid())
    )
  );

-- ---------------------------------------------------------------------------
-- notifications: recipient only. Created by triggers.
-- ---------------------------------------------------------------------------
create policy notifications_select on public.notifications
  for select to authenticated using (recipient_id = (select auth.uid()));
create policy notifications_update on public.notifications
  for update to authenticated
  using (recipient_id = (select auth.uid()))
  with check (recipient_id = (select auth.uid()));
create policy notifications_delete on public.notifications
  for delete to authenticated using (recipient_id = (select auth.uid()));

create or replace function private.notify_on_follow()
returns trigger
language plpgsql
security definer
set search_path = ''
as $$
begin
  insert into public.notifications (recipient_id, actor_id, type)
  values (
    new.followee_id,
    new.follower_id,
    (case when new.status = 'accepted' then 'follow' else 'follow_request' end)::public.notification_type
  );
  return null;
end;
$$;

create trigger followers_notify
  after insert on public.followers
  for each row execute function private.notify_on_follow();

create or replace function private.notify_on_like()
returns trigger
language plpgsql
security definer
set search_path = ''
as $$
begin
  insert into public.notifications (recipient_id, actor_id, type, activity_id)
  select a.user_id, new.user_id, 'like', new.activity_id
  from public.activities a
  where a.id = new.activity_id and a.user_id <> new.user_id;
  return null;
end;
$$;

create trigger activity_likes_notify
  after insert on public.activity_likes
  for each row execute function private.notify_on_like();

create or replace function private.notify_on_comment()
returns trigger
language plpgsql
security definer
set search_path = ''
as $$
begin
  insert into public.notifications (recipient_id, actor_id, type, activity_id, comment_id)
  select a.user_id, new.user_id, 'comment', new.activity_id, new.id
  from public.activities a
  where a.id = new.activity_id and a.user_id <> new.user_id;
  return null;
end;
$$;

create trigger activity_comments_notify
  after insert on public.activity_comments
  for each row execute function private.notify_on_comment();

-- ---------------------------------------------------------------------------
-- content_reports: write-only for the reporter (moderation reads with the service role).
-- ---------------------------------------------------------------------------
create policy content_reports_insert on public.content_reports
  for insert to authenticated with check (reporter_id = (select auth.uid()));
create policy content_reports_select on public.content_reports
  for select to authenticated using (reporter_id = (select auth.uid()));

-- ---------------------------------------------------------------------------
-- Simple per-user rate limits for user-generated content.
-- ---------------------------------------------------------------------------
create index activity_comments_user_time_idx on public.activity_comments (user_id, created_at);
create index content_reports_reporter_time_idx on public.content_reports (reporter_id, created_at);

create or replace function private.enforce_comment_rate_limit()
returns trigger
language plpgsql
security definer
set search_path = ''
as $$
begin
  if (select count(*) from public.activity_comments
      where user_id = new.user_id
        and created_at > clock_timestamp() - interval '1 minute') >= 10 then
    raise exception 'rate limit: too many comments, try again in a minute'
      using errcode = 'P0429';
  end if;
  return new;
end;
$$;

create trigger activity_comments_rate_limit
  before insert on public.activity_comments
  for each row execute function private.enforce_comment_rate_limit();

create or replace function private.enforce_report_rate_limit()
returns trigger
language plpgsql
security definer
set search_path = ''
as $$
begin
  if (select count(*) from public.content_reports
      where reporter_id = new.reporter_id
        and created_at > clock_timestamp() - interval '1 hour') >= 20 then
    raise exception 'rate limit: too many reports, try again later'
      using errcode = 'P0429';
  end if;
  return new;
end;
$$;

create trigger content_reports_rate_limit
  before insert on public.content_reports
  for each row execute function private.enforce_report_rate_limit();
