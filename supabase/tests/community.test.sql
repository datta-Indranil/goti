-- Phase 5 community: feed visibility, likes, comments, notifications, people, photos.
begin;
\ir 00_helpers.sql

select tests.create_user('ann', 'Ann Rider');
select tests.create_user('ben', 'Ben Hossain');
select tests.create_user('cat', 'Cat Lee');
select tests.create_user('dan', 'Dan Blocked');
select tests.create_user('eve', 'Eve Pending');

update public.profiles set username = 'ann_rider' where id = tests.uid('ann');
update public.profiles set username = 'ben100' where id = tests.uid('ben');

-- Ann's rides (as owner role): public, followers, private, incomplete; one by Ben.
insert into public.activities
  (id, user_id, title, start_time, end_time, elapsed_time_s, moving_time_s, distance_m,
   visibility, client_updated_at)
values
  ('00000000-0000-7000-8000-0000000c0001', tests.uid('ann'), 'Public ride',
   '2026-12-10 06:00+06', '2026-12-10 07:00+06', 3600, 3500, 20000, 'public', now()),
  ('00000000-0000-7000-8000-0000000c0002', tests.uid('ann'), 'Followers ride',
   '2026-12-11 06:00+06', '2026-12-11 07:00+06', 3600, 3500, 30000, 'followers', now()),
  ('00000000-0000-7000-8000-0000000c0003', tests.uid('ann'), 'Private ride',
   '2026-12-12 06:00+06', '2026-12-12 07:00+06', 3600, 3500, 40000, 'private', now()),
  ('00000000-0000-7000-8000-0000000c0004', tests.uid('ann'), 'Still uploading',
   '2026-12-13 06:00+06', '2026-12-13 07:00+06', 3600, 3500, 50000, 'public', now()),
  ('00000000-0000-7000-8000-0000000c0005', tests.uid('ben'), 'Ben ride',
   '2026-12-14 06:00+06', '2026-12-14 07:00+06', 3600, 3500, 10000, 'followers', now());
select tests.mark_complete('00000000-0000-7000-8000-0000000c0001');
select tests.mark_complete('00000000-0000-7000-8000-0000000c0002');
select tests.mark_complete('00000000-0000-7000-8000-0000000c0003');
select tests.mark_complete('00000000-0000-7000-8000-0000000c0005');

set local role authenticated;

-- ---------------------------------------------------------------------------
-- Following
-- ---------------------------------------------------------------------------
select tests.authenticate('ben');
insert into public.followers (follower_id, followee_id) values (tests.uid('ben'), tests.uid('ann'));
select tests.authenticate('dan');
insert into public.followers (follower_id, followee_id) values (tests.uid('dan'), tests.uid('ann'));

select tests.authenticate('ann');
update public.user_settings set auto_accept_followers = false where user_id = tests.uid('ann');
select tests.authenticate('eve');
insert into public.followers (follower_id, followee_id) values (tests.uid('eve'), tests.uid('ann'));
select tests.eq((select i_follow from public.profile_card(tests.uid('ann'))), 'pending',
                'a request to a person who approves followers is pending');

-- Cat asks and withdraws: Ann's request notice disappears with it.
select tests.authenticate('cat');
insert into public.followers (follower_id, followee_id) values (tests.uid('cat'), tests.uid('ann'));
delete from public.followers where follower_id = tests.uid('cat') and followee_id = tests.uid('ann');

select tests.authenticate('ann');
insert into public.blocked_users (blocker_id, blocked_id) values (tests.uid('ann'), tests.uid('dan'));

select tests.eq((select count(*)::int from public.follow_list(tests.uid('ann'), 'followers')),
                2, 'your followers list has the accepted follower and the pending request');
select tests.eq((select status from public.follow_list(tests.uid('ann'), 'followers') limit 1),
                'pending', 'pending requests come first');
select tests.eq((select pending_request_count from public.profile_card(tests.uid('ann'))), 1,
                'your profile card counts waiting requests');
select tests.throws($q$select * from public.follow_list(tests.uid('ann'), 'friends')$q$,
                    '22023', 'follow_list only knows followers and following');

-- ---------------------------------------------------------------------------
-- Feed
-- ---------------------------------------------------------------------------
select tests.authenticate('ben');
select tests.eq((select array_agg(title order by start_time desc)::text from public.activity_feed()),
                '{"Ben ride","Followers ride","Public ride"}',
                'feed: your rides and the shared rides of people you follow, newest first');
select tests.eq((select title from public.activity_feed(p_limit => 1)), 'Ben ride',
                'feed pages: first page');
select tests.eq((select title from public.activity_feed(
                   p_before_start => '2026-12-14 06:00+06',
                   p_before_id => '00000000-0000-7000-8000-0000000c0005', p_limit => 1)),
                'Followers ride', 'feed pages: the next page starts after the last card');

select tests.authenticate('eve');
select tests.eq((select count(*)::int from public.activity_feed()), 0,
                'a pending follower sees nothing of the person in the feed');
select tests.eq((select count(*)::int from public.activity_feed(tests.uid('ann'))), 1,
                'a pending follower sees only public rides on the profile');

select tests.authenticate('cat');
select tests.eq((select count(*)::int from public.activity_feed()), 0,
                'the feed has only people you follow');
select tests.eq((select title from public.activity_feed(tests.uid('ann'))), 'Public ride',
                'a stranger sees only public, finished rides on a profile');

select tests.authenticate('dan');
select tests.eq((select count(*)::int from public.activity_feed(tests.uid('ann'))), 0,
                'a blocked person sees no rides');
select tests.eq((select count(*)::int from public.profile_card(tests.uid('ann'))), 0,
                'a blocked person cannot open the profile');
select tests.eq((select count(*)::int from public.search_profiles('ann')), 0,
                'a blocked person cannot find the profile');

select tests.authenticate('ann');
select tests.eq((select count(*)::int from public.activity_feed()), 3,
                'your own feed includes your private rides but not unfinished uploads');

-- ---------------------------------------------------------------------------
-- Likes and comments
-- ---------------------------------------------------------------------------
select tests.authenticate('ben');
insert into public.activity_likes (activity_id, user_id)
values ('00000000-0000-7000-8000-0000000c0002', tests.uid('ben'));
delete from public.activity_likes
 where activity_id = '00000000-0000-7000-8000-0000000c0002' and user_id = tests.uid('ben');
insert into public.activity_likes (activity_id, user_id)
values ('00000000-0000-7000-8000-0000000c0002', tests.uid('ben'));
select tests.throws(format($q$insert into public.activity_likes (activity_id, user_id)
                              values ('00000000-0000-7000-8000-0000000c0005', %L)$q$, tests.uid('ben')),
                    '42501', 'you cannot like your own ride');
select tests.eq((select liked_by_me from public.activity_cards(
                   array['00000000-0000-7000-8000-0000000c0002']::uuid[])), true,
                'the card says you liked it');

insert into public.activity_comments (id, activity_id, user_id, body)
values ('00000000-0000-7000-8000-0000000cc001', '00000000-0000-7000-8000-0000000c0001',
        tests.uid('ben'), 'Great pace!');
select tests.throws($q$update public.activity_comments
                      set activity_id = '00000000-0000-7000-8000-0000000c0003'
                      where id = '00000000-0000-7000-8000-0000000cc001'$q$,
                    '42501', 'a comment cannot be moved to another activity');

select tests.authenticate('cat');
insert into public.activity_comments (id, activity_id, user_id, body)
values ('00000000-0000-7000-8000-0000000cc002', '00000000-0000-7000-8000-0000000c0001',
        tests.uid('cat'), 'Nice route');
select tests.eq((select bool_or(can_delete) from public.activity_comment_list(
                   '00000000-0000-7000-8000-0000000c0001') where user_id = tests.uid('ben')),
                false, 'you cannot delete other people''s comments');

select tests.authenticate('ben');
insert into public.blocked_users (blocker_id, blocked_id) values (tests.uid('ben'), tests.uid('cat'));
select tests.eq((select array_agg(body order by created_at)::text from public.activity_comment_list(
                   '00000000-0000-7000-8000-0000000c0001')),
                '{"Great pace!"}', 'comments of people you blocked are hidden');
select tests.eq((select comment_count from public.activity_cards(
                   array['00000000-0000-7000-8000-0000000c0001']::uuid[])), 1,
                'and not counted');

select tests.authenticate('ann');
select tests.eq((select comment_count from public.activity_cards(
                   array['00000000-0000-7000-8000-0000000c0001']::uuid[])), 2,
                'the owner still sees both comments');
select tests.eq((select bool_and(can_delete) from public.activity_comment_list(
                   '00000000-0000-7000-8000-0000000c0001')), true,
                'the owner may delete any comment on their ride');
select tests.eq((select like_count from public.activity_cards(
                   array['00000000-0000-7000-8000-0000000c0002']::uuid[])), 1,
                'like count');
select tests.eq((select liked_by_me from public.activity_cards(
                   array['00000000-0000-7000-8000-0000000c0002']::uuid[])), false,
                'liked_by_me is per viewer');
select tests.eq((select count(*)::int from public.activity_likers('00000000-0000-7000-8000-0000000c0002')),
                1, 'likers list');

-- ---------------------------------------------------------------------------
-- Notifications
-- ---------------------------------------------------------------------------
select tests.eq((select count(*)::int from public.my_notifications() where type = 'like'), 1,
                'like, unlike, like again notifies once');
select tests.eq((select count(*)::int from public.my_notifications()
                  where actor_id = tests.uid('cat') and type = 'follow_request'), 0,
                'a withdrawn request leaves no notice');
select tests.eq((select count(*)::int from public.my_notifications()
                  where actor_id = tests.uid('dan')), 0,
                'blocking removes that person''s notifications');
select tests.eq((select comment_excerpt from public.my_notifications()
                  where type = 'comment' and actor_id = tests.uid('ben')), 'Great pace!',
                'comment notifications carry the text');
select tests.eq((select request_pending from public.my_notifications()
                  where type = 'follow_request'), true, 'an open request is marked pending');

update public.followers set status = 'accepted'
 where follower_id = tests.uid('eve') and followee_id = tests.uid('ann');
select tests.eq((select request_pending from public.my_notifications()
                  where type = 'follow_request'), false, 'an approved request is no longer pending');

select tests.eq(public.unread_notification_count() > 0, true, 'unread count');
select tests.eq(public.mark_notifications_read() > 0, true, 'mark all read');
select tests.eq(public.unread_notification_count(), 0, 'nothing unread afterwards');

select tests.authenticate('eve');
select tests.eq((select type from public.my_notifications() where actor_id = tests.uid('ann')),
                'follow_accepted', 'the follower hears that the request was approved');
select tests.eq((select count(*)::int from public.activity_feed()), 2,
                'and now sees the followers ride in the feed');

-- ---------------------------------------------------------------------------
-- People
-- ---------------------------------------------------------------------------
select tests.authenticate('ben');
select tests.eq((select follower_count from public.profile_card(tests.uid('ann'))), 2,
                'follower count (blocked Dan is gone, Eve approved)');
select tests.eq((select i_follow from public.profile_card(tests.uid('ann'))), 'accepted',
                'you follow them');
select tests.eq((select activity_count from public.profile_card(tests.uid('ann'))), 2,
                'activity count is what you may see');
select tests.eq((select username from public.search_profiles('ann_r')), 'ann_rider',
                'search by username prefix');
select tests.eq((select count(*)::int from public.search_profiles('RIDER')), 1,
                'search by display name, ignoring case');
select tests.eq((select count(*)::int from public.search_profiles('a')), 0,
                'search needs at least 2 characters');
select tests.eq((select count(*)::int from public.search_profiles('%%')), 0,
                '% is a literal character, not a wildcard');
select tests.eq((select count(*)::int from public.search_profiles('n_r')), 0,
                '_ is a literal character, not a wildcard');
select tests.eq((select count(*)::int from public.search_profiles('ben')), 0,
                'you are not in your own search results');
select tests.eq((select count(*)::int from public.search_profiles('cat')), 0,
                'people you blocked are not in your search results');

select tests.authenticate('ann');
select tests.eq((select display_name from public.my_blocked_users()), 'Dan Blocked',
                'your block list shows who you blocked');
select tests.authenticate('ben');
select tests.eq((select count(*)::int from public.my_blocked_users()
                  where id = tests.uid('dan')), 0, 'and only yours');

-- ---------------------------------------------------------------------------
-- Activity columns that only the server writes
-- ---------------------------------------------------------------------------
select tests.authenticate('ben');
insert into public.activities
  (id, user_id, title, description, activity_type, source, start_time, end_time,
   elapsed_time_s, moving_time_s, distance_m, average_speed_mps, max_speed_mps,
   elevation_gain_m, calories_estimate, visibility, point_count, client_updated_at)
values ('00000000-0000-7000-8000-0000000c0006', tests.uid('ben'), 'Sync upsert', null, 'ride',
        'recorded', '2026-12-15 06:00+06', '2026-12-15 07:00+06', 3600, 3500, 1000, 3, 8, 10,
        null, 'public', 0, now())
on conflict (id) do update set
  id = excluded.id, user_id = excluded.user_id, title = excluded.title,
  description = excluded.description, activity_type = excluded.activity_type,
  source = excluded.source, start_time = excluded.start_time, end_time = excluded.end_time,
  elapsed_time_s = excluded.elapsed_time_s, moving_time_s = excluded.moving_time_s,
  distance_m = excluded.distance_m, average_speed_mps = excluded.average_speed_mps,
  max_speed_mps = excluded.max_speed_mps, elevation_gain_m = excluded.elevation_gain_m,
  calories_estimate = excluded.calories_estimate, visibility = excluded.visibility,
  point_count = excluded.point_count, client_updated_at = excluded.client_updated_at;
select tests.eq((select title from public.activities where id = '00000000-0000-7000-8000-0000000c0006'),
                'Sync upsert', 'the columns sync sends are writable');
select tests.throws(format($q$insert into public.activities
                              (id, user_id, title, start_time, end_time, elapsed_time_s,
                               moving_time_s, client_updated_at, upload_state)
                              values (gen_random_uuid(), %L, 'x', now(), now(), 0, 0, now(),
                                      'complete')$q$, tests.uid('ben')),
                    '42501', 'upload_state cannot be sent by clients');

-- ---------------------------------------------------------------------------
-- Photos
-- ---------------------------------------------------------------------------
select tests.authenticate('ann');
insert into storage.objects (bucket_id, name)
values ('activity-photos', tests.uid('ann') || '/00000000-0000-7000-8000-0000000c0001/p1.jpg'),
       ('activity-photos', tests.uid('ann') || '/00000000-0000-7000-8000-0000000c0003/p2.jpg');
select tests.throws(format($q$insert into storage.objects (bucket_id, name)
                              values ('activity-photos', %L)$q$,
                           tests.uid('ann') || '/00000000-0000-7000-8000-0000000c0005/x.jpg'),
                    '42501', 'photos go only under your own activities');
select tests.throws(format($q$insert into storage.objects (bucket_id, name)
                              values ('activity-photos', %L)$q$,
                           tests.uid('ben') || '/00000000-0000-7000-8000-0000000c0005/x.jpg'),
                    '42501', 'and only in your own folder');

insert into public.activity_photos (activity_id, user_id, storage_path, width, height)
values ('00000000-0000-7000-8000-0000000c0001', tests.uid('ann'),
        tests.uid('ann') || '/00000000-0000-7000-8000-0000000c0001/p1.jpg', 1600, 1200),
       ('00000000-0000-7000-8000-0000000c0003', tests.uid('ann'),
        tests.uid('ann') || '/00000000-0000-7000-8000-0000000c0003/p2.jpg', 1600, 1200);
select tests.throws(format($q$insert into public.activity_photos (activity_id, user_id, storage_path)
                              values ('00000000-0000-7000-8000-0000000c0001', %L, %L)$q$,
                           tests.uid('ann'), tests.uid('ann') || '/elsewhere/p.jpg'),
                    '22023', 'a photo row must point into its own activity folder');
select tests.throws(format($q$insert into public.activity_photos (activity_id, user_id, storage_path)
                              select '00000000-0000-7000-8000-0000000c0001', %L,
                                     %L || '/00000000-0000-7000-8000-0000000c0001/n' || g || '.jpg'
                              from generate_series(2, 11) g$q$,
                           tests.uid('ann'), tests.uid('ann')),
                    'P0413', 'at most 10 photos per activity');
-- Fill up to 10, then a retried insert of an existing photo is still accepted.
insert into public.activity_photos (id, activity_id, user_id, storage_path)
select ('00000000-0000-7000-8000-0000000cf0' || lpad(g::text, 2, '0'))::uuid,
       '00000000-0000-7000-8000-0000000c0003', tests.uid('ann'),
       tests.uid('ann') || '/00000000-0000-7000-8000-0000000c0003/f' || g || '.jpg'
from generate_series(1, 9) g;
insert into public.activity_photos (id, activity_id, user_id, storage_path)
values ('00000000-0000-7000-8000-0000000cf001', '00000000-0000-7000-8000-0000000c0003',
        tests.uid('ann'), tests.uid('ann') || '/00000000-0000-7000-8000-0000000c0003/f1.jpg')
on conflict (id) do nothing;
select tests.eq((select count(*)::int from public.activity_photos
                  where activity_id = '00000000-0000-7000-8000-0000000c0003'), 10,
                'a retried insert at the limit is not refused or duplicated');
update storage.objects set metadata = '{"replaced": true}'
 where name = tests.uid('ann') || '/00000000-0000-7000-8000-0000000c0001/p1.jpg';
select tests.eq((select metadata ->> 'replaced' from storage.objects
                  where name = tests.uid('ann') || '/00000000-0000-7000-8000-0000000c0001/p1.jpg'),
                'true', 'you can replace your own photo file (upload retry)');

select tests.eq((select cardinality(photo_paths) from public.activity_cards(
                   array['00000000-0000-7000-8000-0000000c0001']::uuid[])), 1,
                'cards list the photos');

select tests.authenticate('cat');
select tests.eq((select count(*)::int from storage.objects
                  where bucket_id = 'activity-photos' and name like '%/p1.jpg'), 1,
                'a photo of a public ride can be read by others');
select tests.eq((select count(*)::int from storage.objects
                  where bucket_id = 'activity-photos' and name like '%/p2.jpg'), 0,
                'a photo of a private ride cannot');
select tests.eq((select count(*)::int from public.activity_photos), 1,
                'nor can its row');
update storage.objects set metadata = '{"hacked": true}'
 where name like '%/p1.jpg';
reset role;
select tests.eq((select metadata ->> 'hacked' from storage.objects where name like '%/p1.jpg'),
                null, 'nobody else can replace your photo file');
set local role authenticated;

reset role;
rollback;
