-- Phase 5: community.
--
-- Read paths are SECURITY INVOKER functions, so every row they return has already passed
-- the RLS policies of 20261211000200_rls.sql (visibility, blocking, upload complete). The
-- few SECURITY DEFINER functions say why they need it and filter by auth.uid() themselves.
--
-- Also tightens a few write paths found while building the community features:
--   * activities: clients may write only the columns sync sends. route_geometry (the
--     shared, trimmed line) and upload_state are server-owned.
--   * activity_comments: only the body can be edited (not moved to another activity).
--   * blocked users' comments and likes are hidden from you, and theirs from you.
--   * notifications are not repeated by follow/unfollow or like/unlike loops.
--   * follows and likes have a per-user rate limit, like comments and reports already do.

-- ---------------------------------------------------------------------------
-- Activities: column privileges
-- ---------------------------------------------------------------------------
revoke insert, update on public.activities from authenticated;
grant insert (id, user_id, title, description, activity_type, source, start_time, end_time,
              elapsed_time_s, moving_time_s, distance_m, average_speed_mps, max_speed_mps,
              elevation_gain_m, calories_estimate, visibility, point_count,
              client_updated_at)
  on public.activities to authenticated;
grant update (id, user_id, title, description, activity_type, source, start_time, end_time,
              elapsed_time_s, moving_time_s, distance_m, average_speed_mps, max_speed_mps,
              elevation_gain_m, calories_estimate, visibility, point_count,
              client_updated_at, deleted_at)
  on public.activities to authenticated;

-- Finishing an upload sets upload_state, which clients can no longer write, so the
-- function now runs as its owner. It still only touches the caller's own activity.
create or replace function public.finalize_activity_upload(
  p_activity_id uuid,
  p_expected_points integer
)
returns public.activities
language plpgsql
security definer
set search_path = ''
as $$
declare
  v_me uuid := (select auth.uid());
  v_count integer;
  v_row public.activities;
begin
  if v_me is null then
    raise exception 'sign in required' using errcode = '42501';
  end if;

  select count(*) into v_count
  from public.activity_points
  where activity_id = p_activity_id
    and user_id = v_me;

  if v_count <> p_expected_points then
    raise exception 'incomplete upload: % of % points received', v_count, p_expected_points
      using errcode = 'P0409';
  end if;

  perform set_config('goti.finalizing', 'on', true);
  update public.activities
     set upload_state = 'complete',
         point_count = v_count
   where id = p_activity_id
     and user_id = v_me
  returning * into v_row;
  perform set_config('goti.finalizing', '', true);

  if v_row.id is null then
    raise exception 'activity not found' using errcode = 'P0002';
  end if;

  perform private.build_shared_geometry(p_activity_id);
  select * into v_row from public.activities where id = p_activity_id;
  return v_row;
end;
$$;

revoke all on function public.finalize_activity_upload(uuid, integer) from public, anon;
grant execute on function public.finalize_activity_upload(uuid, integer) to authenticated;

-- ---------------------------------------------------------------------------
-- Comments and likes: blocking hides both directions; comments can't be moved.
-- ---------------------------------------------------------------------------
drop policy activity_comments_select on public.activity_comments;
create policy activity_comments_select on public.activity_comments
  for select to authenticated
  using (
    user_id = (select auth.uid())
    or (
      deleted_at is null
      and not private.is_blocked_between(user_id, (select auth.uid()))
      and exists (select 1 from public.activities a where a.id = activity_id)
    )
  );

drop policy activity_likes_select on public.activity_likes;
create policy activity_likes_select on public.activity_likes
  for select to authenticated
  using (
    user_id = (select auth.uid())
    or (
      not private.is_blocked_between(user_id, (select auth.uid()))
      and exists (select 1 from public.activities a where a.id = activity_id)
    )
  );

revoke update on public.activity_comments from authenticated;
grant update (body) on public.activity_comments to authenticated;

-- ---------------------------------------------------------------------------
-- Notifications
-- ---------------------------------------------------------------------------
-- Sent to the follower when their request is approved. Only used at run time, so it is
-- safe to add in the same transaction as the functions below.
alter type public.notification_type add value if not exists 'follow_accepted';

-- Following, unfollowing and following again within a day doesn't notify twice.
create or replace function private.notify_on_follow()
returns trigger
language plpgsql
security definer
set search_path = ''
as $$
declare
  v_type public.notification_type :=
    (case when new.status = 'accepted' then 'follow' else 'follow_request' end)::public.notification_type;
begin
  if not exists (
    select 1 from public.notifications n
    where n.recipient_id = new.followee_id
      and n.actor_id = new.follower_id
      and n.type = v_type
      and n.created_at > clock_timestamp() - interval '1 day'
  ) then
    insert into public.notifications (recipient_id, actor_id, type)
    values (new.followee_id, new.follower_id, v_type);
  end if;
  return null;
end;
$$;

create or replace function private.notify_on_follow_change()
returns trigger
language plpgsql
security definer
set search_path = ''
as $$
begin
  if tg_op = 'UPDATE' then
    if old.status = 'pending' and new.status = 'accepted' then
      insert into public.notifications (recipient_id, actor_id, type)
      values (new.follower_id, new.followee_id, 'follow_accepted'::public.notification_type);
    end if;
    return null;
  end if;
  -- DELETE: a request that was declined or withdrawn disappears from the inbox.
  if old.status = 'pending' then
    delete from public.notifications n
    where n.recipient_id = old.followee_id
      and n.actor_id = old.follower_id
      and n.type = 'follow_request';
  end if;
  return null;
end;
$$;

create trigger followers_notify_change
  after update or delete on public.followers
  for each row execute function private.notify_on_follow_change();

-- One like notification per person and activity, however often they toggle it.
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
  where a.id = new.activity_id
    and a.user_id <> new.user_id
    and not exists (
      select 1 from public.notifications n
      where n.recipient_id = a.user_id
        and n.actor_id = new.user_id
        and n.type = 'like'
        and n.activity_id = new.activity_id
    );
  return null;
end;
$$;

-- Blocking also clears the notifications between the two people.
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
  delete from public.notifications
  where (recipient_id = new.blocker_id and actor_id = new.blocked_id)
     or (recipient_id = new.blocked_id and actor_id = new.blocker_id);
  return null;
end;
$$;

-- ---------------------------------------------------------------------------
-- Rate limits for follows and likes (comments and reports have theirs already).
-- ---------------------------------------------------------------------------
create index followers_follower_time_idx on public.followers (follower_id, created_at);
create index activity_likes_user_time_idx on public.activity_likes (user_id, created_at);

create or replace function private.enforce_follow_rate_limit()
returns trigger
language plpgsql
security definer
set search_path = ''
as $$
begin
  if (select count(*) from public.followers
      where follower_id = new.follower_id
        and created_at > clock_timestamp() - interval '1 hour') >= 60 then
    raise exception 'rate limit: too many follows, try again later' using errcode = 'P0429';
  end if;
  return new;
end;
$$;

create trigger followers_rate_limit
  before insert on public.followers
  for each row execute function private.enforce_follow_rate_limit();

create or replace function private.enforce_like_rate_limit()
returns trigger
language plpgsql
security definer
set search_path = ''
as $$
begin
  if (select count(*) from public.activity_likes
      where user_id = new.user_id
        and created_at > clock_timestamp() - interval '1 hour') >= 300 then
    raise exception 'rate limit: too many likes, try again later' using errcode = 'P0429';
  end if;
  return new;
end;
$$;

create trigger activity_likes_rate_limit
  before insert on public.activity_likes
  for each row execute function private.enforce_like_rate_limit();

-- ---------------------------------------------------------------------------
-- Activity cards and the feed
-- ---------------------------------------------------------------------------
create type public.activity_card as (
  id                 uuid,
  user_id            uuid,
  username           text,
  display_name       text,
  avatar_path        text,
  title              text,
  description        text,
  activity_type      text,
  start_time         timestamptz,
  elapsed_time_s     integer,
  moving_time_s      integer,
  distance_m         double precision,
  average_speed_mps  double precision,
  max_speed_mps      double precision,
  elevation_gain_m   double precision,
  visibility         text,
  like_count         integer,
  comment_count      integer,
  liked_by_me        boolean,
  photo_paths        text[]
);

-- Finished activities with these ids that the caller may see.
create or replace function public.activity_cards(p_ids uuid[])
returns setof public.activity_card
language sql
stable
security invoker
set search_path = ''
as $$
  select a.id, a.user_id, p.username, p.display_name, p.avatar_path,
         a.title, a.description, a.activity_type::text, a.start_time,
         a.elapsed_time_s, a.moving_time_s, a.distance_m, a.average_speed_mps,
         a.max_speed_mps, a.elevation_gain_m, a.visibility::text,
         (select count(*)::int from public.activity_likes l where l.activity_id = a.id),
         (select count(*)::int from public.activity_comments c
           where c.activity_id = a.id and c.deleted_at is null),
         exists (select 1 from public.activity_likes l
                  where l.activity_id = a.id and l.user_id = (select auth.uid())),
         array(select ph.storage_path from public.activity_photos ph
                where ph.activity_id = a.id order by ph.created_at, ph.id limit 10)
  from public.activities a
  join public.profiles p on p.id = a.user_id
  where a.id = any (p_ids[1:100])
    and a.upload_state = 'complete'
    and a.deleted_at is null;
$$;

-- Newest first. Without p_user: your own activities and those of people you follow
-- (accepted). With p_user: that person's activities you may see. Page with the
-- (start_time, id) of the last card.
create or replace function public.activity_feed(
  p_user uuid default null,
  p_before_start timestamptz default null,
  p_before_id uuid default null,
  p_limit integer default 20
)
returns setof public.activity_card
language sql
stable
security invoker
set search_path = ''
as $$
  select c.*
  from public.activity_cards(array(
    select a.id
    from public.activities a
    where a.upload_state = 'complete'
      and a.deleted_at is null
      and case
            when p_user is null then
              a.user_id = (select auth.uid())
              or exists (select 1 from public.followers f
                          where f.follower_id = (select auth.uid())
                            and f.followee_id = a.user_id
                            and f.status = 'accepted')
            else a.user_id = p_user
          end
      and (p_before_start is null
           or (a.start_time, a.id) <
              (p_before_start, coalesce(p_before_id, 'ffffffff-ffff-ffff-ffff-ffffffffffff'::uuid)))
    order by a.start_time desc, a.id desc
    limit least(greatest(coalesce(p_limit, 20), 1), 50)
  )) c
  order by c.start_time desc, c.id desc;
$$;

-- ---------------------------------------------------------------------------
-- People
-- ---------------------------------------------------------------------------
-- A profile as the caller may see it (no row if either side blocked the other).
create or replace function public.profile_card(p_user uuid)
returns table (
  id                     uuid,
  username               text,
  display_name           text,
  bio                    text,
  city                   text,
  avatar_path            text,
  created_at             timestamptz,
  follower_count         integer,
  following_count        integer,
  activity_count         integer,
  total_distance_m       double precision,
  i_follow               text,     -- null | pending | accepted
  follows_me             text,     -- null | pending | accepted
  pending_request_count  integer,  -- yours only
  is_me                  boolean
)
language sql
stable
security invoker
set search_path = ''
as $$
  select p.id, p.username, p.display_name, p.bio, p.city, p.avatar_path, p.created_at,
         (select count(*)::int from public.followers f
           where f.followee_id = p.id and f.status = 'accepted'),
         (select count(*)::int from public.followers f
           where f.follower_id = p.id and f.status = 'accepted'),
         (select count(*)::int from public.activities a
           where a.user_id = p.id and a.upload_state = 'complete' and a.deleted_at is null),
         (select coalesce(sum(a.distance_m), 0)::double precision from public.activities a
           where a.user_id = p.id and a.upload_state = 'complete' and a.deleted_at is null),
         (select f.status::text from public.followers f
           where f.follower_id = (select auth.uid()) and f.followee_id = p.id),
         (select f.status::text from public.followers f
           where f.follower_id = p.id and f.followee_id = (select auth.uid())),
         case when p.id = (select auth.uid()) then
           (select count(*)::int from public.followers f
             where f.followee_id = p.id and f.status = 'pending')
         else 0 end,
         p.id = (select auth.uid())
  from public.profiles p
  where p.id = p_user;
$$;

-- Username prefix or display-name substring, at least 2 characters. % and _ are literal.
create or replace function public.search_profiles(p_query text, p_limit integer default 20)
returns table (
  id            uuid,
  username      text,
  display_name  text,
  avatar_path   text,
  city          text,
  i_follow      text
)
language sql
stable
security invoker
set search_path = ''
as $$
  with q as (
    select lower(btrim(coalesce(p_query, ''))) as raw,
           replace(replace(replace(lower(btrim(coalesce(p_query, ''))),
                   '\', '\\'), '%', '\%'), '_', '\_') as pat
  )
  select p.id, p.username, p.display_name, p.avatar_path, p.city,
         (select f.status::text from public.followers f
           where f.follower_id = (select auth.uid()) and f.followee_id = p.id)
  from public.profiles p, q
  where char_length(q.raw) between 2 and 60
    and p.id <> (select auth.uid())
    and (p.username like q.pat || '%' or lower(p.display_name) like '%' || q.pat || '%')
  order by (p.username = q.raw) desc nulls last,
           (p.username like q.pat || '%') desc nulls last,
           lower(p.display_name), p.id
  limit least(greatest(coalesce(p_limit, 20), 1), 50);
$$;

-- Followers or following of a user. Yours include pending requests (first); others'
-- only accepted follows (RLS).
create or replace function public.follow_list(
  p_user uuid,
  p_kind text,
  p_limit integer default 50,
  p_offset integer default 0
)
returns table (
  id            uuid,
  username      text,
  display_name  text,
  avatar_path   text,
  status        text,
  since         timestamptz,
  i_follow      text
)
language plpgsql
stable
security invoker
set search_path = ''
as $$
begin
  if p_kind not in ('followers', 'following') then
    raise exception 'kind must be followers or following' using errcode = '22023';
  end if;
  return query
    select p.id, p.username, p.display_name, p.avatar_path, f.status::text, f.created_at,
           (select g.status::text from public.followers g
             where g.follower_id = (select auth.uid()) and g.followee_id = p.id)
    from public.followers f
    join public.profiles p
      on p.id = case when p_kind = 'followers' then f.follower_id else f.followee_id end
    where (case when p_kind = 'followers' then f.followee_id else f.follower_id end) = p_user
    order by (f.status = 'pending') desc, f.created_at desc, p.id
    limit least(greatest(coalesce(p_limit, 50), 1), 100)
    offset greatest(coalesce(p_offset, 0), 0);
end;
$$;

-- People you blocked. SECURITY DEFINER because profiles of blocked people are hidden
-- from you by RLS; this returns only your own block list.
create or replace function public.my_blocked_users()
returns table (
  id            uuid,
  username      text,
  display_name  text,
  avatar_path   text,
  blocked_at    timestamptz
)
language sql
stable
security definer
set search_path = ''
as $$
  select p.id, p.username, p.display_name, p.avatar_path, b.created_at
  from public.blocked_users b
  join public.profiles p on p.id = b.blocked_id
  where b.blocker_id = (select auth.uid())
  order by b.created_at desc;
$$;

-- ---------------------------------------------------------------------------
-- Comments and likes
-- ---------------------------------------------------------------------------
-- The latest p_limit comments, oldest first.
create or replace function public.activity_comment_list(
  p_activity uuid,
  p_limit integer default 200
)
returns table (
  id            uuid,
  activity_id   uuid,
  user_id       uuid,
  username      text,
  display_name  text,
  avatar_path   text,
  body          text,
  created_at    timestamptz,
  can_delete    boolean
)
language sql
stable
security invoker
set search_path = ''
as $$
  select * from (
    select c.id, c.activity_id, c.user_id, p.username, p.display_name, p.avatar_path,
           c.body, c.created_at,
           c.user_id = (select auth.uid())
             or exists (select 1 from public.activities a
                         where a.id = c.activity_id and a.user_id = (select auth.uid()))
    from public.activity_comments c
    join public.profiles p on p.id = c.user_id
    where c.activity_id = p_activity
      and c.deleted_at is null
    order by c.created_at desc, c.id desc
    limit least(greatest(coalesce(p_limit, 200), 1), 500)
  ) latest
  order by created_at, id;
$$;

create or replace function public.activity_likers(p_activity uuid, p_limit integer default 200)
returns table (
  id            uuid,
  username      text,
  display_name  text,
  avatar_path   text,
  liked_at      timestamptz
)
language sql
stable
security invoker
set search_path = ''
as $$
  select p.id, p.username, p.display_name, p.avatar_path, l.created_at
  from public.activity_likes l
  join public.profiles p on p.id = l.user_id
  where l.activity_id = p_activity
  order by l.created_at desc, p.id
  limit least(greatest(coalesce(p_limit, 200), 1), 500);
$$;

-- ---------------------------------------------------------------------------
-- Notification inbox
-- ---------------------------------------------------------------------------
create or replace function public.my_notifications(
  p_before timestamptz default null,
  p_before_id uuid default null,
  p_limit integer default 30
)
returns table (
  id                  uuid,
  type                text,
  created_at          timestamptz,
  read_at             timestamptz,
  actor_id            uuid,
  actor_username      text,
  actor_display_name  text,
  actor_avatar_path   text,
  activity_id         uuid,
  activity_title      text,
  comment_id          uuid,
  comment_excerpt     text,
  request_pending     boolean
)
language sql
stable
security invoker
set search_path = ''
as $$
  select n.id, n.type::text, n.created_at, n.read_at,
         n.actor_id, p.username, p.display_name, p.avatar_path,
         n.activity_id, a.title, n.comment_id, left(c.body, 140),
         n.type = 'follow_request' and exists (
           select 1 from public.followers f
           where f.follower_id = n.actor_id and f.followee_id = n.recipient_id
             and f.status = 'pending')
  from public.notifications n
  left join public.profiles p on p.id = n.actor_id
  left join public.activities a on a.id = n.activity_id
  left join public.activity_comments c on c.id = n.comment_id
  where n.recipient_id = (select auth.uid())
    -- hides people you blocked or who blocked you (their profile is not visible)
    and (n.actor_id is null or p.id is not null)
    and (p_before is null
         or (n.created_at, n.id) <
            (p_before, coalesce(p_before_id, 'ffffffff-ffff-ffff-ffff-ffffffffffff'::uuid)))
  order by n.created_at desc, n.id desc
  limit least(greatest(coalesce(p_limit, 30), 1), 100);
$$;

create or replace function public.unread_notification_count()
returns integer
language sql
stable
security invoker
set search_path = ''
as $$
  select count(*)::int
  from public.notifications n
  left join public.profiles p on p.id = n.actor_id
  where n.recipient_id = (select auth.uid())
    and n.read_at is null
    and (n.actor_id is null or p.id is not null);
$$;

-- Marks everything up to p_up_to (default: all) as read. Returns how many changed.
create or replace function public.mark_notifications_read(p_up_to timestamptz default null)
returns integer
language plpgsql
security invoker
set search_path = ''
as $$
declare
  n integer;
begin
  update public.notifications
     set read_at = now()
   where recipient_id = (select auth.uid())
     and read_at is null
     and (p_up_to is null or created_at <= p_up_to);
  get diagnostics n = row_count;
  return n;
end;
$$;

-- ---------------------------------------------------------------------------
-- Activity photos: private bucket, path <user_id>/<activity_id>/<name>.jpg
-- Readable by whoever may see the photo's row (that is, the activity).
-- ---------------------------------------------------------------------------
insert into storage.buckets (id, name, public, file_size_limit, allowed_mime_types)
values ('activity-photos', 'activity-photos', false, 5 * 1024 * 1024, array['image/jpeg'])
on conflict (id) do nothing;

create policy activity_photos_objects_insert on storage.objects
  for insert to authenticated
  with check (
    bucket_id = 'activity-photos'
    and (storage.foldername(name))[1] = (select auth.uid())::text
    and exists (
      select 1 from public.activities a
      where a.id::text = (storage.foldername(name))[2]
        and a.user_id = (select auth.uid())
    )
  );

-- Uploads use upsert so a retried upload replaces its own file.
create policy activity_photos_objects_update on storage.objects
  for update to authenticated
  using (
    bucket_id = 'activity-photos'
    and (storage.foldername(name))[1] = (select auth.uid())::text
  )
  with check (
    bucket_id = 'activity-photos'
    and (storage.foldername(name))[1] = (select auth.uid())::text
  );

create policy activity_photos_objects_delete on storage.objects
  for delete to authenticated
  using (
    bucket_id = 'activity-photos'
    and (storage.foldername(name))[1] = (select auth.uid())::text
  );

create policy activity_photos_objects_select on storage.objects
  for select to authenticated
  using (
    bucket_id = 'activity-photos'
    and (
      (storage.foldername(name))[1] = (select auth.uid())::text
      or exists (select 1 from public.activity_photos ph where ph.storage_path = name)
    )
  );

create or replace function private.activity_photos_before_insert()
returns trigger
language plpgsql
security definer
set search_path = ''
as $$
begin
  -- A retried insert of an existing photo is left to ON CONFLICT DO NOTHING.
  if exists (select 1 from public.activity_photos where id = new.id) then
    return new;
  end if;
  if new.storage_path !~ ('^' || new.user_id::text || '/' || new.activity_id::text
                          || '/[A-Za-z0-9_-]{1,64}\.jpg$') then
    raise exception 'photo path must be <user>/<activity>/<name>.jpg' using errcode = '22023';
  end if;
  if (select count(*) from public.activity_photos
      where activity_id = new.activity_id) >= 10 then
    raise exception 'an activity can have at most 10 photos' using errcode = 'P0413';
  end if;
  new.created_at := clock_timestamp();
  return new;
end;
$$;

create trigger activity_photos_before_insert
  before insert on public.activity_photos
  for each row execute function private.activity_photos_before_insert();

-- Clients don't edit photo rows (delete and add again).
revoke update on public.activity_photos from authenticated;

-- ---------------------------------------------------------------------------
-- Grants
-- ---------------------------------------------------------------------------
revoke all on function public.activity_cards(uuid[]) from public, anon;
revoke all on function public.activity_feed(uuid, timestamptz, uuid, integer) from public, anon;
revoke all on function public.profile_card(uuid) from public, anon;
revoke all on function public.search_profiles(text, integer) from public, anon;
revoke all on function public.follow_list(uuid, text, integer, integer) from public, anon;
revoke all on function public.my_blocked_users() from public, anon;
revoke all on function public.activity_comment_list(uuid, integer) from public, anon;
revoke all on function public.activity_likers(uuid, integer) from public, anon;
revoke all on function public.my_notifications(timestamptz, uuid, integer) from public, anon;
revoke all on function public.unread_notification_count() from public, anon;
revoke all on function public.mark_notifications_read(timestamptz) from public, anon;

grant execute on function public.activity_cards(uuid[]) to authenticated;
grant execute on function public.activity_feed(uuid, timestamptz, uuid, integer) to authenticated;
grant execute on function public.profile_card(uuid) to authenticated;
grant execute on function public.search_profiles(text, integer) to authenticated;
grant execute on function public.follow_list(uuid, text, integer, integer) to authenticated;
grant execute on function public.my_blocked_users() to authenticated;
grant execute on function public.activity_comment_list(uuid, integer) to authenticated;
grant execute on function public.activity_likers(uuid, integer) to authenticated;
grant execute on function public.my_notifications(timestamptz, uuid, integer) to authenticated;
grant execute on function public.unread_notification_count() to authenticated;
grant execute on function public.mark_notifications_read(timestamptz) to authenticated;
