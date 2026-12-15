-- Saved routes: owner-only by default, tombstones, routing quota.
begin;
\ir 00_helpers.sql

select tests.create_user('ria');
select tests.create_user('oli');
select tests.authenticate('ria');
set local role authenticated;

insert into public.routes (id, user_id, name, distance_m, client_updated_at)
values ('00000000-0000-7000-8000-0000000000f1', tests.uid('ria'), 'Lake loop', 12000, now());
insert into public.route_points (route_id, user_id, seq, latitude, longitude, elevation)
select '00000000-0000-7000-8000-0000000000f1', tests.uid('ria'), g, 23.78 + g * 0.001, 90.41, 10
from generate_series(0, 2) g;

select tests.authenticate('oli');
select tests.eq((select count(*)::int from public.routes), 0,
                'a private route is invisible to others');
select tests.eq((select count(*)::int from public.route_points
                 where route_id = '00000000-0000-7000-8000-0000000000f1'), 0,
                'and so are its points');
select tests.throws($q$insert into public.route_points (route_id, user_id, seq, latitude, longitude)
                       values ('00000000-0000-7000-8000-0000000000f1', tests.uid('oli'), 9, 1, 1)$q$,
                    '23503', 'nobody can add points to someone else''s route');

select tests.authenticate('ria');
update public.routes set deleted_at = now(), client_updated_at = now() + interval '1 second'
 where id = '00000000-0000-7000-8000-0000000000f1';
update public.routes set deleted_at = null, name = 'Back?', client_updated_at = now() + interval '2 seconds'
 where id = '00000000-0000-7000-8000-0000000000f1';
select tests.eq((select deleted_at is not null from public.routes
                 where id = '00000000-0000-7000-8000-0000000000f1'), true,
                'a route tombstone stays deleted');

-- Routing quota: 20 a minute.
select public.take_routing_quota() from generate_series(1, 20);
reset role;
select tests.eq((select count(*)::int from private.routing_requests
                 where user_id = tests.uid('ria')), 20, 'each request is counted');
set local role authenticated;
select tests.throws($q$select count(*) from private.routing_requests$q$, '42501',
                    'clients cannot read the request log');
select tests.throws($q$select public.take_routing_quota()$q$, 'P0429',
                    'the 21st request in a minute is refused');
select tests.authenticate('oli');
select public.take_routing_quota();
select tests.eq(1, 1, 'one user''s quota doesn''t affect another');

reset role;
set local role anon;
select tests.throws($q$select public.take_routing_quota()$q$, '42501',
                    'anonymous callers have no quota');
reset role;
rollback;
