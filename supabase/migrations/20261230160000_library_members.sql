-- Who may use the library. Change a person's role in Supabase: Table Editor, library_members, role.
--   none    no access (where every new account starts)
--   viewer  watches movies, and nothing else
--   admin   also sees photos and files, uploads, changes and deletes
-- Safe to run again: it changes nobody's role.

do $$ begin
  create type public.library_role as enum ('none', 'viewer', 'admin');
exception when duplicate_object then null; end $$;

create table if not exists public.library_members (
  user_id uuid primary key references auth.users (id) on delete cascade,
  email text,
  role public.library_role not null default 'none',
  added timestamptz not null default now()
);

-- A signed-in person can read their own role and change nothing, not even that.
alter table public.library_members enable row level security;
revoke all on public.library_members from public, anon, authenticated;
grant select on public.library_members to authenticated;
drop policy if exists "Own role" on public.library_members;
create policy "Own role" on public.library_members for select to authenticated using (user_id = (select auth.uid()));

-- Every account gets its row by itself, so there is always one to change.
create or replace function public.library_add_member() returns trigger language plpgsql security definer set search_path = '' as $$
begin
  insert into public.library_members (user_id, email) values (new.id, new.email)
  on conflict (user_id) do update set email = excluded.email;
  return new;
end $$;
revoke all on function public.library_add_member() from public, anon, authenticated;
drop trigger if exists library_add_member on auth.users;
create trigger library_add_member after insert or update of email on auth.users for each row execute function public.library_add_member();
insert into public.library_members (user_id, email) select id, email from auth.users on conflict (user_id) do nothing;
