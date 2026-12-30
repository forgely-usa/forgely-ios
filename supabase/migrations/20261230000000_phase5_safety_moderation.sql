-- Forgely Backend Phase 5: App Store safety & moderation (Guideline 1.2)
-- plus a Security Advisor fix for public.public_profiles.
--
-- Run this after:
--   20261224000000_phase1.sql
--   20261224000001_phase1_social.sql
--   20261224000002_feed_photos_profile.sql
--   20261224000003_follow_profile.sql
--   20261224000003_notifications.sql
--
-- Safe to re-run: objects use IF NOT EXISTS / CREATE OR REPLACE / DROP POLICY IF EXISTS /
-- DROP TRIGGER IF EXISTS. public.public_profiles is converted from a view to a table
-- only when it is still a view.

create extension if not exists "pgcrypto";

-- ---------------------------------------------------------------------------
-- reports  (Guideline 1.2: users can flag posts, comments, and people)
-- Clients insert and read their own rows. Review happens off-device.
-- ---------------------------------------------------------------------------

create table if not exists public.reports (
  id uuid primary key default gen_random_uuid(),
  reporter_id uuid not null references public.profiles (id) on delete cascade,
  target_type text not null check (target_type in ('post', 'comment', 'user')),
  target_id text not null,
  reason text not null,
  details text,
  status text not null default 'open' check (status in ('open', 'reviewed', 'dismissed', 'actioned')),
  created_at timestamptz not null default now(),
  reviewed_at timestamptz
);

create index if not exists reports_reporter_idx on public.reports (reporter_id, created_at desc);
create index if not exists reports_status_idx on public.reports (status, created_at desc);

alter table public.reports enable row level security;

drop policy if exists reports_insert_own on public.reports;
create policy reports_insert_own on public.reports
  for insert
  to authenticated
  with check (reporter_id = auth.uid());

drop policy if exists reports_select_own on public.reports;
create policy reports_select_own on public.reports
  for select
  to authenticated
  using (reporter_id = auth.uid());

revoke all on public.reports from public;
grant select, insert on public.reports to authenticated;

-- ---------------------------------------------------------------------------
-- blocks
-- ---------------------------------------------------------------------------

create table if not exists public.blocks (
  blocker_id uuid not null references public.profiles (id) on delete cascade,
  blocked_id uuid not null references public.profiles (id) on delete cascade,
  created_at timestamptz not null default now(),
  primary key (blocker_id, blocked_id),
  check (blocker_id <> blocked_id)
);

create index if not exists blocks_blocked_idx on public.blocks (blocked_id);

alter table public.blocks enable row level security;

drop policy if exists blocks_select_own on public.blocks;
create policy blocks_select_own on public.blocks
  for select
  to authenticated
  using (blocker_id = auth.uid());

drop policy if exists blocks_insert_own on public.blocks;
create policy blocks_insert_own on public.blocks
  for insert
  to authenticated
  with check (blocker_id = auth.uid());

drop policy if exists blocks_delete_own on public.blocks;
create policy blocks_delete_own on public.blocks
  for delete
  to authenticated
  using (blocker_id = auth.uid());

revoke all on public.blocks from public;
grant select, insert, delete on public.blocks to authenticated;

-- Drop follows in both directions so a block also unfollows cleanly.
-- SECURITY DEFINER so the reverse follow (blocked_id -> blocker_id) can be removed.
create or replace function public.unfollow_on_block()
returns trigger
language plpgsql
security definer
set search_path = public
as $$
begin
  delete from public.follows
  where (follower_id = new.blocker_id and following_id = new.blocked_id)
     or (follower_id = new.blocked_id and following_id = new.blocker_id);
  return new;
end;
$$;

revoke all on function public.unfollow_on_block() from public;

drop trigger if exists blocks_unfollow on public.blocks;
create trigger blocks_unfollow
after insert on public.blocks
for each row execute function public.unfollow_on_block();

-- ---------------------------------------------------------------------------
-- hidden_posts
-- ---------------------------------------------------------------------------

create table if not exists public.hidden_posts (
  user_id uuid not null references public.profiles (id) on delete cascade,
  post_id text not null,
  created_at timestamptz not null default now(),
  primary key (user_id, post_id)
);

alter table public.hidden_posts enable row level security;

drop policy if exists hidden_posts_select_own on public.hidden_posts;
create policy hidden_posts_select_own on public.hidden_posts
  for select
  to authenticated
  using (user_id = auth.uid());

drop policy if exists hidden_posts_insert_own on public.hidden_posts;
create policy hidden_posts_insert_own on public.hidden_posts
  for insert
  to authenticated
  with check (user_id = auth.uid());

drop policy if exists hidden_posts_delete_own on public.hidden_posts;
create policy hidden_posts_delete_own on public.hidden_posts
  for delete
  to authenticated
  using (user_id = auth.uid());

revoke all on public.hidden_posts from public;
grant select, insert, delete on public.hidden_posts to authenticated;

-- ---------------------------------------------------------------------------
-- First-post Community Guidelines acceptance
-- ---------------------------------------------------------------------------

alter table public.profiles
  add column if not exists community_guidelines_accepted_at timestamptz;

-- ---------------------------------------------------------------------------
-- public.public_profiles: replace the SECURITY DEFINER view with a real table.
-- Current view columns (20261224000001_phase1_social.sql):
--   id, handle, display_name, bio, is_creator
-- ---------------------------------------------------------------------------

do $$
declare
  kind "char";
begin
  select c.relkind into kind
  from pg_class c
  join pg_namespace n on n.oid = c.relnamespace
  where n.nspname = 'public'
    and c.relname = 'public_profiles';

  if kind = 'v' then
    execute 'drop view if exists public.public_profiles cascade';
  elsif kind = 'm' then
    execute 'drop materialized view if exists public.public_profiles cascade';
  end if;
end $$;

create table if not exists public.public_profiles (
  id uuid primary key references public.profiles (id) on delete cascade,
  handle text,
  display_name text not null default '',
  bio text not null default '',
  is_creator boolean not null default false
);

alter table public.public_profiles add column if not exists handle text;
alter table public.public_profiles add column if not exists display_name text;
alter table public.public_profiles add column if not exists bio text;
alter table public.public_profiles add column if not exists is_creator boolean;

update public.public_profiles
set display_name = coalesce(display_name, ''),
    bio = coalesce(bio, ''),
    is_creator = coalesce(is_creator, false)
where display_name is null or bio is null or is_creator is null;

alter table public.public_profiles alter column display_name set default '';
alter table public.public_profiles alter column bio set default '';
alter table public.public_profiles alter column is_creator set default false;
alter table public.public_profiles alter column display_name set not null;
alter table public.public_profiles alter column bio set not null;
alter table public.public_profiles alter column is_creator set not null;

insert into public.public_profiles (id, handle, display_name, bio, is_creator)
select
  p.id,
  p.handle,
  coalesce(p.display_name, ''),
  coalesce(p.bio, ''),
  coalesce(p.is_creator, false)
from public.profiles p
on conflict (id) do update
set
  handle = excluded.handle,
  display_name = excluded.display_name,
  bio = excluded.bio,
  is_creator = excluded.is_creator;

create or replace function public.sync_public_profile()
returns trigger
language plpgsql
security definer
set search_path = public
as $$
begin
  if tg_op = 'DELETE' then
    delete from public.public_profiles where id = old.id;
    return old;
  end if;

  insert into public.public_profiles (id, handle, display_name, bio, is_creator)
  values (
    new.id,
    new.handle,
    coalesce(new.display_name, ''),
    coalesce(new.bio, ''),
    coalesce(new.is_creator, false)
  )
  on conflict (id) do update
  set
    handle = excluded.handle,
    display_name = excluded.display_name,
    bio = excluded.bio,
    is_creator = excluded.is_creator;

  return new;
end;
$$;

revoke all on function public.sync_public_profile() from public;

drop trigger if exists profiles_sync_public_profile on public.profiles;
create trigger profiles_sync_public_profile
after insert or update or delete on public.profiles
for each row execute function public.sync_public_profile();

alter table public.public_profiles enable row level security;

drop policy if exists public_profiles_select_all on public.public_profiles;
create policy public_profiles_select_all on public.public_profiles
  for select
  to anon, authenticated
  using (true);

revoke all on public.public_profiles from public;
grant select on public.public_profiles to anon, authenticated;
