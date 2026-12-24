-- LOCAL DEVELOPMENT ONLY. THIS IS NOT A MIGRATION: never copy it to supabase/migrations.
--
-- Supabase provides auth.users; plain Postgres does not. This creates the smallest
-- stand-in that lets the real migrations and the seed run. Applied by scripts/dev-db.sh.
-- It aborts if it finds a real Supabase database.

do $$
begin
  if exists (select 1 from pg_roles where rolname in ('supabase_admin', 'supabase_auth_admin'))
     or (to_regclass('auth.users') is not null
         and obj_description(to_regclass('auth.users'), 'pg_class')
             is distinct from 'LOCAL DEV STUB') then
    raise exception 'local_auth_stub.sql must never run on a Supabase database';
  end if;
end
$$;

create schema if not exists auth;
create table if not exists auth.users (id uuid primary key);
comment on table auth.users is 'LOCAL DEV STUB';

-- Users referenced by supabase/seed.sql. The test users in Supabase Auth must be created with
-- these same ids, because the API finds the staff member by the id in the access token.
insert into auth.users (id) values
  ('90000000-0000-4000-8000-000000000001'),
  ('90000000-0000-4000-8000-000000000002'),
  ('90000000-0000-4000-8000-000000000003'),
  ('90000000-0000-4000-8000-000000000004'),
  ('90000000-0000-4000-8000-000000000005'),
  ('90000000-0000-4000-8000-000000000006')
on conflict (id) do nothing;
