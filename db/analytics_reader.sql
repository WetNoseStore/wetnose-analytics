-- Read-only access for analytics and Row Level Security on the store database.
-- Run in the Supabase SQL Editor as the table owner. Safe to re-run.
-- Set the password separately, never in this file:
--   alter role analytics_reader password '<password>';
--
-- The table owner and service_role bypass RLS, so the store keeps working.
-- anon and authenticated get no policy and therefore no rows through the public API.

begin;

do $$
begin
    if not exists (select from pg_roles where rolname = 'analytics_reader') then
        create role analytics_reader login;
    end if;
end $$;

grant usage on schema public to analytics_reader;
grant select on all tables in schema public to analytics_reader;
alter default privileges in schema public grant select on tables to analytics_reader;

-- users: every column except password_hash. A new column needs an explicit grant here.
revoke select on public.users from analytics_reader;
grant select (
    user_id, email, first_name, last_name, phone, created_at, acquisition_channel, utm_campaign
) on public.users to analytics_reader;

do $$
declare
    t record;
begin
    for t in select tablename from pg_tables where schemaname = 'public'
    loop
        execute format('alter table public.%I enable row level security', t.tablename);
        execute format('drop policy if exists analytics_reader_select on public.%I', t.tablename);
        execute format(
            'create policy analytics_reader_select on public.%I for select to analytics_reader using (true)',
            t.tablename
        );
    end loop;

    -- a view runs with its owner's rights by default and would bypass the policies above
    for t in select viewname from pg_views where schemaname = 'public'
    loop
        execute format('alter view public.%I set (security_invoker = true)', t.viewname);
    end loop;
end $$;

commit;
