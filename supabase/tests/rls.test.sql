-- Row Level Security and privacy enforcement tests.
-- Cast: alice (activity owner), bob (follower), carol (stranger), dave (blocked by alice).
begin;
\ir 00_helpers.sql

-- ---------------------------------------------------------------------------
-- Setup (as the migration owner)
-- ---------------------------------------------------------------------------
select tests.create_user('alice', 'Alice Rahman');
select tests.create_user('bob');
select tests.create_user('carol');
select tests.create_user('dave');

select tests.eq((select display_name from public.profiles where id = tests.uid('alice')),
                'Alice Rahman', 'signup trigger copies display_name into the profile');
select tests.eq((select default_activity_visibility::text from public.user_settings
                 where user_id = tests.uid('bob')),
                'followers', 'new users default to followers-only activities');

insert into public.blocked_users (blocker_id, blocked_id)
values (tests.uid('alice'), tests.uid('dave'));

-- Alice's activities (inserted as owner role; RLS tested separately below).
insert into public.activities
  (id, user_id, title, start_time, end_time, elapsed_time_s, moving_time_s, distance_m,
   visibility, client_updated_at)
values
  ('00000000-0000-7000-8000-000000000001', tests.uid('alice'), 'Public ride',
   '2026-12-01 06:00+06', '2026-12-01 07:00+06', 3600, 3300, 20000, 'public', now()),
  ('00000000-0000-7000-8000-000000000002', tests.uid('alice'), 'Followers ride',
   '2026-12-02 06:00+06', '2026-12-02 07:00+06', 3600, 3300, 20000, 'followers', now()),
  ('00000000-0000-7000-8000-000000000003', tests.uid('alice'), 'Private ride',
   '2026-12-03 06:00+06', '2026-12-03 07:00+06', 3600, 3300, 20000, 'private', now()),
  ('00000000-0000-7000-8000-000000000004', tests.uid('alice'), 'Still uploading',
   '2026-12-04 06:00+06', '2026-12-04 07:00+06', 3600, 3300, 20000, 'public', now());

select tests.mark_complete('00000000-0000-7000-8000-000000000001');
select tests.mark_complete('00000000-0000-7000-8000-000000000002');
select tests.mark_complete('00000000-0000-7000-8000-000000000003');

insert into public.activity_points
  (activity_id, user_id, seq, recorded_at, latitude, longitude, processing_status)
values
  ('00000000-0000-7000-8000-000000000001', tests.uid('alice'), 0, '2026-12-01 06:00+06',
   23.8103, 90.4125, 'accepted'),
  ('00000000-0000-7000-8000-000000000001', tests.uid('alice'), 1, '2026-12-01 06:00:01+06',
   23.8104, 90.4126, 'accepted');

-- ---------------------------------------------------------------------------
-- anon: no table access at all
-- ---------------------------------------------------------------------------
set local role anon;
select tests.throws('select count(*) from public.activities', '42501',
                    'anon cannot read activities');
select tests.throws('select count(*) from public.profiles', '42501',
                    'anon cannot read profiles');
reset role;

-- ---------------------------------------------------------------------------
-- bob follows alice (alice auto-accepts by default)
-- ---------------------------------------------------------------------------
select tests.authenticate('bob');
set local role authenticated;
insert into public.followers (follower_id, followee_id) values (tests.uid('bob'), tests.uid('alice'));
select tests.eq((select status::text from public.followers
                 where follower_id = tests.uid('bob') and followee_id = tests.uid('alice')),
                'accepted', 'auto-accepted follow is accepted');
select tests.throws(
  format('insert into public.followers (follower_id, followee_id) values (%L, %L)',
         tests.uid('carol'), tests.uid('alice')),
  '42501', 'cannot create a follow on behalf of someone else');
reset role;

-- ---------------------------------------------------------------------------
-- Activity visibility matrix
-- ---------------------------------------------------------------------------
select tests.authenticate('alice');
set local role authenticated;
select tests.eq((select count(*) from public.activities), 4::bigint,
                'owner sees all own activities, including incomplete uploads');
select tests.eq((select count(*) from public.activity_points), 2::bigint,
                'owner sees own GPS points');
reset role;

select tests.authenticate('bob');
set local role authenticated;
select tests.eq((select count(*) from public.activities), 2::bigint,
                'follower sees public + followers-only, not private or incomplete');
select tests.eq((select count(*) from public.activity_points), 0::bigint,
                'follower never sees raw GPS points');
select tests.eq((select count(*) from public.user_settings
                 where user_id = tests.uid('alice')), 0::bigint,
                'other users cannot read settings');
reset role;

select tests.authenticate('carol');
set local role authenticated;
select tests.eq((select count(*) from public.activities), 1::bigint,
                'stranger sees only the completed public activity');
select tests.eq((select title from public.activities limit 1), 'Public ride',
                'stranger sees the public ride');
select tests.eq((select count(*) from public.activity_points), 0::bigint,
                'stranger never sees raw GPS points of a public activity');
reset role;

select tests.authenticate('dave');
set local role authenticated;
select tests.eq((select count(*) from public.activities), 0::bigint,
                'blocked user sees none of the blocker''s activities');
select tests.eq((select count(*) from public.profiles where id = tests.uid('alice')), 0::bigint,
                'blocked user cannot see the blocker''s profile');
select tests.throws(
  format('insert into public.followers (follower_id, followee_id) values (%L, %L)',
         tests.uid('dave'), tests.uid('alice')),
  '42501', 'blocked user cannot follow the blocker');
reset role;

-- ---------------------------------------------------------------------------
-- Write protection on activities
-- ---------------------------------------------------------------------------
select tests.authenticate('bob');
set local role authenticated;
select tests.throws(
  format($q$insert into public.activities
           (id, user_id, title, start_time, end_time, elapsed_time_s, moving_time_s,
            client_updated_at)
         values (gen_random_uuid(), %L, 'Forged', now(), now(), 0, 0, now())$q$,
         tests.uid('alice')),
  '42501', 'cannot insert an activity owned by someone else');

update public.activities set title = 'Hacked' where id = '00000000-0000-7000-8000-000000000001';
reset role;
select tests.eq((select title from public.activities where id = '00000000-0000-7000-8000-000000000001'),
                'Public ride', 'cannot update another user''s activity');

select tests.authenticate('alice');
set local role authenticated;
select tests.throws($q$update public.activities set upload_state = 'complete'
                      where id = '00000000-0000-7000-8000-000000000004'$q$,
                    '42501', 'upload_state is not writable by clients');
select tests.eq((select upload_state::text from public.activities
                 where id = '00000000-0000-7000-8000-000000000004'),
                'incomplete', 'clients cannot mark an upload complete directly');

-- Last writer wins: an older client_updated_at is ignored.
update public.activities
set title = 'Newer title', client_updated_at = now() + interval '1 minute'
where id = '00000000-0000-7000-8000-000000000002';
update public.activities
set title = 'Stale title', client_updated_at = now() - interval '1 day'
where id = '00000000-0000-7000-8000-000000000002';
select tests.eq((select title from public.activities
                 where id = '00000000-0000-7000-8000-000000000002'),
                'Newer title', 'stale write from another device is ignored');

select tests.throws(
  $q$update public.activities set user_id = gen_random_uuid()
     where id = '00000000-0000-7000-8000-000000000002'$q$,
  '42501', 'activity owner cannot be changed');

-- Idempotent re-upload of the same activity id does not create a duplicate.
insert into public.activities
  (id, user_id, title, start_time, end_time, elapsed_time_s, moving_time_s, client_updated_at)
values ('00000000-0000-7000-8000-000000000004', tests.uid('alice'), 'Still uploading',
        '2026-12-04 06:00+06', '2026-12-04 07:00+06', 3600, 3300, now())
on conflict (id) do update set title = excluded.title, client_updated_at = excluded.client_updated_at;
select tests.eq((select count(*) from public.activities
                 where id = '00000000-0000-7000-8000-000000000004'), 1::bigint,
                're-uploading the same activity id is idempotent');
reset role;

-- ---------------------------------------------------------------------------
-- Follow approval flow
-- ---------------------------------------------------------------------------
update public.user_settings set auto_accept_followers = false where user_id = tests.uid('alice');

select tests.authenticate('carol');
set local role authenticated;
insert into public.followers (follower_id, followee_id) values (tests.uid('carol'), tests.uid('alice'));
select tests.eq((select status::text from public.followers
                 where follower_id = tests.uid('carol')), 'pending',
                'follow request is pending when the followee requires approval');
update public.followers set status = 'accepted'
where follower_id = tests.uid('carol') and followee_id = tests.uid('alice');
reset role;
select tests.eq((select status::text from public.followers
                 where follower_id = tests.uid('carol')), 'pending',
                'requester cannot approve their own follow request');

select tests.authenticate('carol');
set local role authenticated;
select tests.eq((select count(*) from public.activities), 1::bigint,
                'pending follower still sees only public activities');
reset role;

select tests.authenticate('alice');
set local role authenticated;
update public.followers set status = 'accepted'
where follower_id = tests.uid('carol') and followee_id = tests.uid('alice');
reset role;

select tests.authenticate('carol');
set local role authenticated;
select tests.eq((select count(*) from public.activities), 2::bigint,
                'approved follower sees followers-only activities');
reset role;

-- ---------------------------------------------------------------------------
-- Likes, comments, notifications
-- ---------------------------------------------------------------------------
select tests.authenticate('bob');
set local role authenticated;
insert into public.activity_likes (activity_id, user_id)
values ('00000000-0000-7000-8000-000000000001', tests.uid('bob'));
select tests.throws(
  format($q$insert into public.activity_likes (activity_id, user_id)
           values ('00000000-0000-7000-8000-000000000003', %L)$q$, tests.uid('bob')),
  '42501', 'cannot like an activity you cannot see');
insert into public.activity_comments (activity_id, user_id, body)
values ('00000000-0000-7000-8000-000000000002', tests.uid('bob'), 'Great pace!');
select tests.eq((select count(*) from public.notifications), 0::bigint,
                'users cannot read other users'' notifications');
reset role;

select tests.authenticate('alice');
set local role authenticated;
select tests.throws(
  format($q$insert into public.activity_likes (activity_id, user_id)
           values ('00000000-0000-7000-8000-000000000001', %L)$q$, tests.uid('alice')),
  '42501', 'cannot like your own activity');
select tests.eq((select count(*) from public.notifications where type = 'like'), 1::bigint,
                'owner is notified of a like');
select tests.eq((select count(*) from public.notifications where type = 'comment'), 1::bigint,
                'owner is notified of a comment');
select tests.eq((select count(*) from public.notifications where type = 'follow'), 1::bigint,
                'owner is notified of an auto-accepted follow');
select tests.eq((select count(*) from public.notifications where type = 'follow_request'), 1::bigint,
                'owner is notified of a follow request');
update public.notifications set read_at = now();
select tests.eq((select count(*) from public.notifications where read_at is null), 0::bigint,
                'recipient can mark notifications read');
select tests.throws($q$update public.notifications set type = 'like'$q$, '42501',
                    'recipient cannot rewrite notification content');
select tests.throws(
  format($q$insert into public.notifications (recipient_id, type) values (%L, 'like')$q$,
         tests.uid('alice')),
  '42501', 'clients cannot create notifications');
reset role;

-- ---------------------------------------------------------------------------
-- Blocking removes follows and hides content both ways
-- ---------------------------------------------------------------------------
select tests.authenticate('alice');
set local role authenticated;
insert into public.blocked_users (blocker_id, blocked_id) values (tests.uid('alice'), tests.uid('bob'));
reset role;
select tests.eq((select count(*) from public.followers
                 where follower_id = tests.uid('bob') and followee_id = tests.uid('alice')),
                0::bigint, 'blocking removes the existing follow');

select tests.authenticate('bob');
set local role authenticated;
select tests.eq((select count(*) from public.activities), 0::bigint,
                'blocked user loses access to public and followers-only activities');
select tests.eq((select count(*) from public.blocked_users), 0::bigint,
                'blocked user cannot see the block list');
reset role;

select tests.authenticate('alice');
set local role authenticated;
select tests.eq((select count(*) from public.profiles where id = tests.uid('bob')), 0::bigint,
                'blocker no longer sees the blocked user''s profile');
reset role;

-- ---------------------------------------------------------------------------
-- Owner-only personal data
-- ---------------------------------------------------------------------------
select tests.authenticate('alice');
set local role authenticated;
insert into public.privacy_zones (user_id, label, latitude, longitude, radius_m)
values (tests.uid('alice'), 'Home', 23.81, 90.41, 300);
insert into public.goals (id, user_id, goal_type, period, target_value, starts_on, client_updated_at)
values (gen_random_uuid(), tests.uid('alice'), 'distance', 'week', 100000, '2026-12-07', now());
update public.profiles set bio = 'Dhaka commuter' where id = tests.uid('alice');
reset role;

select tests.authenticate('carol');
set local role authenticated;
select tests.eq((select count(*) from public.privacy_zones), 0::bigint,
                'privacy zones are owner-only');
select tests.eq((select count(*) from public.goals), 0::bigint, 'goals are owner-only');
update public.profiles set bio = 'defaced' where id = tests.uid('alice');
reset role;
select tests.eq((select bio from public.profiles where id = tests.uid('alice')),
                'Dhaka commuter', 'users cannot edit other profiles');

-- ---------------------------------------------------------------------------
-- Storage: avatars only inside your own folder
-- ---------------------------------------------------------------------------
select tests.authenticate('alice');
set local role authenticated;
insert into storage.objects (bucket_id, name, owner)
values ('avatars', tests.uid('alice')::text || '/avatar-1.jpg', tests.uid('alice'));
select tests.throws(
  format($q$insert into storage.objects (bucket_id, name) values ('avatars', %L)$q$,
         tests.uid('carol')::text || '/avatar-1.jpg'),
  '42501', 'cannot upload into another user''s avatar folder');
reset role;

-- ---------------------------------------------------------------------------
-- Rate limiting
-- ---------------------------------------------------------------------------
select tests.authenticate('carol');
set local role authenticated;
insert into public.activity_comments (activity_id, user_id, body)
select '00000000-0000-7000-8000-000000000001', tests.uid('carol'), 'comment ' || g
from generate_series(1, 10) g;
select tests.throws(
  format($q$insert into public.activity_comments (activity_id, user_id, body)
           values ('00000000-0000-7000-8000-000000000001', %L, 'one too many')$q$,
         tests.uid('carol')),
  'P0429', 'the 11th comment within a minute is rejected');
reset role;

rollback;
