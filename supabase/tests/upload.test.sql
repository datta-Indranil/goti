-- Upload protocol: idempotent upserts + finalize_activity_upload().
begin;
\ir 00_helpers.sql

select tests.create_user('uma');
select tests.create_user('vik');

select tests.authenticate('uma');
set local role authenticated;

-- 1. activity row (as the client sends it; upload_state is not sent)
insert into public.activities
  (id, user_id, title, start_time, end_time, elapsed_time_s, moving_time_s, distance_m,
   visibility, point_count, client_updated_at)
values ('00000000-0000-7000-8000-0000000000a1', tests.uid('uma'), 'Morning ride',
        '2026-12-13 06:00+06', '2026-12-13 06:01+06', 60, 55, 300, 'public', 3, now())
on conflict (id) do update set title = excluded.title;

-- 2. points, sent twice (a retried chunk) — duplicates are ignored
insert into public.activity_points
  (activity_id, user_id, seq, recorded_at, latitude, longitude, processing_status)
select '00000000-0000-7000-8000-0000000000a1', tests.uid('uma'), g,
       '2026-12-13 06:00+06'::timestamptz + make_interval(secs => g), 23.78 + g * 0.0001, 90.41,
       'accepted'
from generate_series(0, 1) g
on conflict (activity_id, seq) do nothing;

select tests.throws(
  $q$select public.finalize_activity_upload('00000000-0000-7000-8000-0000000000a1', 3)$q$,
  'P0409', 'finalize refuses an incomplete upload');
select tests.eq((select upload_state::text from public.activities
                 where id = '00000000-0000-7000-8000-0000000000a1'), 'incomplete',
                'activity stays incomplete until every point arrived');

insert into public.activity_points
  (activity_id, user_id, seq, recorded_at, latitude, longitude, processing_status)
select '00000000-0000-7000-8000-0000000000a1', tests.uid('uma'), g,
       '2026-12-13 06:00+06'::timestamptz + make_interval(secs => g), 23.78 + g * 0.0001, 90.41,
       'accepted'
from generate_series(0, 2) g
on conflict (activity_id, seq) do nothing;

-- 3. finalize
select tests.eq(
  (select (public.finalize_activity_upload('00000000-0000-7000-8000-0000000000a1', 3)).upload_state::text),
  'complete', 'finalize completes the upload when the count matches');
select tests.eq((select point_count from public.activities
                 where id = '00000000-0000-7000-8000-0000000000a1'), 3,
                'point_count is set from the server-side count');

-- A retried activity upsert after completion must not undo it.
insert into public.activities
  (id, user_id, title, start_time, end_time, elapsed_time_s, moving_time_s, client_updated_at)
values ('00000000-0000-7000-8000-0000000000a1', tests.uid('uma'), 'Morning ride',
        '2026-12-13 06:00+06', '2026-12-13 06:01+06', 60, 55, now())
on conflict (id) do update set title = excluded.title, client_updated_at = excluded.client_updated_at;
select tests.eq((select upload_state::text from public.activities
                 where id = '00000000-0000-7000-8000-0000000000a1'), 'complete',
                'retrying the activity upsert keeps the upload complete');
select tests.eq(
  (select (public.finalize_activity_upload('00000000-0000-7000-8000-0000000000a1', 3)).upload_state::text),
  'complete', 'finalize is idempotent');
reset role;

-- Another user cannot finalize (or even see) uma's upload.
select tests.authenticate('vik');
set local role authenticated;
select tests.throws(
  $q$select public.finalize_activity_upload('00000000-0000-7000-8000-0000000000a1', 0)$q$,
  'P0002', 'other users cannot finalize someone else''s activity');
reset role;

set local role anon;
select tests.throws(
  $q$select public.finalize_activity_upload('00000000-0000-7000-8000-0000000000a1', 3)$q$,
  '42501', 'anon cannot call finalize');
reset role;

rollback;
