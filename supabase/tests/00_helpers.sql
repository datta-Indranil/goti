-- Assertion helpers shared by every *.test.sql file. Each test file includes this with
-- \ir and runs inside BEGIN ... ROLLBACK, so nothing persists and the tests can also be
-- run against a local Supabase stack (supabase/tests/run_against.sh).

create schema if not exists tests;

create table if not exists tests.users (name text primary key, id uuid not null);

create or replace function tests.eq(actual anyelement, expected anyelement, label text)
returns void
language plpgsql
as $$
begin
  if actual is distinct from expected then
    raise exception 'not ok - % (expected %, got %)', label, expected, actual;
  end if;
  raise notice 'ok - %', label;
end;
$$;

-- Runs `stmt` as the CURRENT role (so RLS applies) and expects it to fail with `state`.
create or replace function tests.throws(stmt text, state text, label text)
returns void
language plpgsql
as $$
begin
  begin
    execute stmt;
  exception when others then
    if sqlstate = state then
      raise notice 'ok - %', label;
      return;
    end if;
    raise exception 'not ok - % (expected SQLSTATE %, got % : %)', label, state, sqlstate, sqlerrm;
  end;
  raise exception 'not ok - % (expected SQLSTATE %, statement succeeded)', label, state;
end;
$$;

create or replace function tests.create_user(name text, display_name text default null)
returns uuid
language plpgsql
as $$
declare
  new_id uuid := gen_random_uuid();
begin
  insert into auth.users (id, email, raw_user_meta_data)
  values (
    new_id,
    name || '-' || substr(new_id::text, 1, 8) || '@goti.test',
    case when display_name is null then '{}'::jsonb
         else jsonb_build_object('display_name', display_name) end
  );
  insert into tests.users values (name, new_id);
  return new_id;
end;
$$;

create or replace function tests.uid(name text)
returns uuid
language sql
stable
as $$ select id from tests.users where users.name = uid.name $$;

-- Sets the JWT claims for the rest of the transaction. Follow with: set local role authenticated;
create or replace function tests.authenticate(name text)
returns void
language sql
as $$
  select set_config(
    'request.jwt.claims',
    json_build_object('sub', tests.uid(name), 'role', 'authenticated')::text,
    true
  );
$$;

-- Simulates private.finalize_activity_upload() (Phase 2) marking an upload complete.
create or replace function tests.mark_complete(activity uuid)
returns void
language plpgsql
as $$
begin
  perform set_config('goti.finalizing', 'on', true);
  update public.activities set upload_state = 'complete' where id = activity;
  perform set_config('goti.finalizing', '', true);
end;
$$;

grant usage on schema tests to anon, authenticated;
grant select on tests.users to anon, authenticated;
grant execute on all functions in schema tests to anon, authenticated;
