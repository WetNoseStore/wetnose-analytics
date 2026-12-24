-- Read-only access to the file exports: one Supabase Auth user, one bucket, select only (D-079).
-- Run in the Supabase SQL Editor after creating the user (Authentication -> Users -> Add user).
-- Replace <user id> with the UID of that user. Safe to run again.

drop policy if exists wetnose_etl_reads_wn_support on storage.objects;

create policy wetnose_etl_reads_wn_support
on storage.objects
for select
to authenticated
using (bucket_id = 'wn_support' and (select auth.uid()) = '<user id>'::uuid);

-- Check: every policy on storage.objects. No other row may give this user insert, update or delete,
-- i.e. a policy for authenticated or public without a condition on the user.
select policyname, cmd, roles, qual, with_check
from pg_policies
where schemaname = 'storage' and tablename = 'objects'
order by policyname;
