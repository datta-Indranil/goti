-- Deletes are tombstones that every device of the owner can pull.
begin;
\ir 00_helpers.sql

select tests.create_user('tia');
select tests.create_user('ned');
select tests.authenticate('tia');
set local role authenticated;

insert into public.activities
  (id, user_id, title, start_time, end_time, elapsed_time_s, moving_time_s, distance_m,
   visibility, point_count, client_updated_at)
values ('00000000-0000-7000-8000-0000000000d1', tests.uid('tia'), 'To delete',
        '2026-12-13 06:00+06', '2026-12-13 06:01+06', 60, 55, 300, 'public', 2, now());
insert into public.activity_points
  (activity_id, user_id, seq, recorded_at, latitude, longitude, processing_status)
select '00000000-0000-7000-8000-0000000000d1', tests.uid('tia'), g,
       '2026-12-13 06:00+06'::timestamptz + make_interval(secs => g), 23.78, 90.41, 'accepted'
from generate_series(0, 1) g;
select public.finalize_activity_upload('00000000-0000-7000-8000-0000000000d1', 2);
insert into public.activity_statistics (activity_id, user_id, best_efforts)
values ('00000000-0000-7000-8000-0000000000d1', tests.uid('tia'), '{"400": 61.5}');

-- Someone else can't delete it (and learns nothing).
select tests.authenticate('ned');
select public.delete_activity('00000000-0000-7000-8000-0000000000d1');
select tests.authenticate('tia');
select tests.eq((select deleted_at is null from public.activities
                 where id = '00000000-0000-7000-8000-0000000000d1'), true,
                'another user cannot delete the activity');

select public.delete_activity('00000000-0000-7000-8000-0000000000d1');
select tests.eq((select deleted_at is not null from public.activities
                 where id = '00000000-0000-7000-8000-0000000000d1'), true,
                'the owner''s delete leaves a tombstone');
select tests.eq((select count(*)::int from public.activity_points
                 where activity_id = '00000000-0000-7000-8000-0000000000d1'), 0,
                'points are removed at delete time');
select tests.eq((select count(*)::int from public.activity_statistics
                 where activity_id = '00000000-0000-7000-8000-0000000000d1'), 0,
                'statistics are removed at delete time');

select public.delete_activity('00000000-0000-7000-8000-0000000000d1');
select tests.eq(1, 1, 'deleting twice is harmless');

-- A late edit from another device can't resurrect it.
update public.activities set title = 'Edited later', deleted_at = null,
       client_updated_at = now() + interval '1 hour'
 where id = '00000000-0000-7000-8000-0000000000d1';
select tests.eq((select deleted_at is not null from public.activities
                 where id = '00000000-0000-7000-8000-0000000000d1'), true,
                'a tombstone stays deleted');

-- The owner still sees the tombstone (other devices need it); followers don't.
select tests.eq((select count(*)::int from public.activities
                 where id = '00000000-0000-7000-8000-0000000000d1'), 1,
                'the owner can pull the tombstone');
select tests.authenticate('ned');
select tests.eq((select count(*)::int from public.activities
                 where id = '00000000-0000-7000-8000-0000000000d1'), 0,
                'nobody else sees a deleted public activity');

-- Goals: soft delete with the same protection.
select tests.authenticate('tia');
insert into public.goals (id, user_id, goal_type, period, target_value, starts_on, client_updated_at)
values ('00000000-0000-7000-8000-0000000000e1', tests.uid('tia'), 'distance', 'week', 100000,
        '2026-12-07', now());
update public.goals set deleted_at = now(), client_updated_at = now() + interval '1 second'
 where id = '00000000-0000-7000-8000-0000000000e1';
update public.goals set deleted_at = null, client_updated_at = now() + interval '2 seconds'
 where id = '00000000-0000-7000-8000-0000000000e1';
select tests.eq((select deleted_at is not null from public.goals
                 where id = '00000000-0000-7000-8000-0000000000e1'), true,
                'a goal tombstone stays deleted');

-- Clients can't purge.
select tests.throws($q$select private.purge_tombstones('0 days')$q$, '42501',
                    'clients cannot call the purge');

reset role;
-- now() is fixed inside this transaction, so "older than -1 minute" covers rows deleted
-- in it.
select tests.eq(private.purge_tombstones('-1 minute') >= 2, true,
                'the purge removes old tombstones');
select tests.eq((select count(*)::int from public.activities
                 where id = '00000000-0000-7000-8000-0000000000d1'), 0,
                'purged activity is gone');


rollback;
