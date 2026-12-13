-- The shareable route of a deleted activity is removed with it.
create or replace function private.clear_deleted_route()
returns trigger
language plpgsql
set search_path = ''
as $$
begin
  if new.deleted_at is not null then
    new.route_geometry := null;
  end if;
  return new;
end;
$$;

create trigger activities_clear_deleted_route
  before update on public.activities
  for each row execute function private.clear_deleted_route();
