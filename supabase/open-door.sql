-- Not part of deploy.sh: run it in the Supabase SQL editor once the owner wants this.
-- Whoever makes an account in one of the apps can watch and listen at once. Uploading, changing and deleting stay with admins.
-- To go back to letting people in one by one, set this default to 'none'. Accounts that already exist keep their role either way.
alter table public.library_members alter column role set default 'viewer';
