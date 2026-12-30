-- What the music app knows about each song. The songs themselves are in Cloudflare R2, under the same id.
-- Safe to run again: it changes no song.

create table if not exists public.songs (
  id uuid primary key,
  title text check (char_length(title) <= 300),
  artist text check (char_length(artist) <= 300),
  album text check (char_length(album) <= 300),
  track integer,
  year integer,
  seconds double precision,
  added timestamptz not null default now()
);

-- Everyone who was let in can read the list. Only admins change it.
alter table public.songs enable row level security;
revoke all on public.songs from public, anon, authenticated;
grant select, insert, update, delete on public.songs to authenticated;
drop policy if exists "Members read" on public.songs;
create policy "Members read" on public.songs for select to authenticated
  using (exists (select 1 from public.library_members m where m.user_id = (select auth.uid()) and m.role in ('viewer', 'admin')));
drop policy if exists "Admins change" on public.songs;
create policy "Admins change" on public.songs for all to authenticated
  using (exists (select 1 from public.library_members m where m.user_id = (select auth.uid()) and m.role = 'admin'))
  with check (exists (select 1 from public.library_members m where m.user_id = (select auth.uid()) and m.role = 'admin'));
