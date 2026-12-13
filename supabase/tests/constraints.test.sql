-- Data integrity constraints: the database rejects impossible values even if a client
-- has a bug.
begin;
\ir 00_helpers.sql

select tests.create_user('erin');
select tests.authenticate('erin');
set local role authenticated;

select tests.throws(
  format($q$insert into public.activities
           (id, user_id, title, start_time, end_time, elapsed_time_s, moving_time_s, client_updated_at)
         values (gen_random_uuid(), %L, 'x', now(), now(), 100, 200, now())$q$, tests.uid('erin')),
  '23514', 'moving time cannot exceed elapsed time');

select tests.throws(
  format($q$insert into public.activities
           (id, user_id, title, start_time, end_time, elapsed_time_s, moving_time_s, client_updated_at)
         values (gen_random_uuid(), %L, 'x', now(), now() - interval '1 hour', 0, 0, now())$q$,
         tests.uid('erin')),
  '23514', 'end time cannot be before start time');

select tests.throws(
  format($q$insert into public.activities
           (id, user_id, title, start_time, end_time, elapsed_time_s, moving_time_s, distance_m,
            client_updated_at)
         values (gen_random_uuid(), %L, 'x', now(), now(), 0, 0, -5, now())$q$, tests.uid('erin')),
  '23514', 'distance cannot be negative');

select tests.throws(
  format($q$insert into public.activities
           (id, user_id, title, start_time, end_time, elapsed_time_s, moving_time_s, client_updated_at)
         values (gen_random_uuid(), %L, '', now(), now(), 0, 0, now())$q$, tests.uid('erin')),
  '23514', 'activity title cannot be empty');

select tests.throws(
  format($q$update public.profiles set username = 'Bad Name!' where id = %L$q$, tests.uid('erin')),
  '23514', 'usernames are lowercase letters, digits and underscores');

update public.profiles set username = 'erin_rides' where id = tests.uid('erin');
select tests.eq((select username from public.profiles where id = tests.uid('erin')), 'erin_rides',
                'a valid username is accepted');

select tests.throws(
  format($q$insert into public.followers (follower_id, followee_id) values (%L, %L)$q$,
         tests.uid('erin'), tests.uid('erin')),
  '23514', 'users cannot follow themselves');

select tests.throws(
  format($q$insert into public.activity_points
           (activity_id, user_id, seq, recorded_at, latitude, longitude, processing_status)
         values (gen_random_uuid(), %L, 0, now(), 95, 0, 'accepted')$q$, tests.uid('erin')),
  '23514', 'latitude outside [-90, 90] is rejected');

select tests.throws(
  format($q$update public.user_settings set start_end_trim_m = 5000 where user_id = %L$q$,
         tests.uid('erin')),
  '23514', 'start/end trim distance is bounded');

reset role;
rollback;
