-- Forgely Backend Phase 1 social follow-up
-- Usernames, public profile search, follows, and a followed-users feed.
--
-- Run this after 20261224000000_phase1.sql.
-- Safe to re-run: objects use IF NOT EXISTS / CREATE OR REPLACE / DROP POLICY IF EXISTS.

-- ---------------------------------------------------------------------------
-- Case-insensitive unique handles
-- ---------------------------------------------------------------------------

create unique index if not exists profiles_handle_lower_idx
  on public.profiles (lower(handle))
  where handle is not null;

-- ---------------------------------------------------------------------------
-- Username availability (anon + authenticated). Caller's own handle is free.
-- Does not expose private profile columns.
-- ---------------------------------------------------------------------------

create or replace function public.is_username_available(candidate text)
returns boolean
language plpgsql
security definer
set search_path = public
as $$
declare
  normalized text;
  uid uuid := auth.uid();
begin
  normalized := lower(trim(both from regexp_replace(coalesce(candidate, ''), '^@+', '')));
  if normalized !~ '^[a-z0-9_]{3,24}$' then
    return false;
  end if;
  return not exists (
    select 1
    from public.profiles p
    where p.handle is not null
      and lower(p.handle) = normalized
      and (uid is null or p.id <> uid)
  );
end;
$$;

revoke all on function public.is_username_available(text) from public;
grant execute on function public.is_username_available(text) to anon, authenticated;

-- ---------------------------------------------------------------------------
-- Public profile surface: only public fields
-- ---------------------------------------------------------------------------

create or replace view public.public_profiles
with (security_invoker = false)
as
select
  p.id,
  p.handle,
  p.display_name,
  p.bio,
  p.is_creator
from public.profiles p
where p.handle is not null
  and length(trim(p.handle)) > 0;

revoke all on public.public_profiles from public;
grant select on public.public_profiles to anon, authenticated;

create or replace function public.search_users(query text, lim int default 20)
returns table (
  id uuid,
  handle text,
  display_name text,
  bio text,
  is_creator boolean
)
language plpgsql
security definer
set search_path = public
as $$
declare
  needle text;
  capped int;
begin
  needle := lower(trim(both from regexp_replace(coalesce(query, ''), '^@+', '')));
  capped := greatest(1, least(coalesce(lim, 20), 50));
  if needle = '' then
    return;
  end if;
  return query
    select p.id, p.handle, p.display_name, p.bio, p.is_creator
    from public.profiles p
    where p.handle is not null
      and (
        lower(p.handle) like needle || '%'
        or lower(p.display_name) like '%' || needle || '%'
      )
    order by
      case when lower(p.handle) = needle then 0
           when lower(p.handle) like needle || '%' then 1
           else 2 end,
      p.display_name
    limit capped;
end;
$$;

revoke all on function public.search_users(text, int) from public;
grant execute on function public.search_users(text, int) to anon, authenticated;

-- ---------------------------------------------------------------------------
-- follows
-- ---------------------------------------------------------------------------

create table if not exists public.follows (
  follower_id uuid not null references public.profiles (id) on delete cascade,
  following_id uuid not null references public.profiles (id) on delete cascade,
  created_at timestamptz not null default timezone('utc', now()),
  primary key (follower_id, following_id),
  check (follower_id <> following_id)
);

create index if not exists follows_following_idx on public.follows (following_id);

alter table public.follows enable row level security;

drop policy if exists follows_select_authenticated on public.follows;
create policy follows_select_authenticated on public.follows
  for select using (auth.role() = 'authenticated');

drop policy if exists follows_insert_own on public.follows;
create policy follows_insert_own on public.follows
  for insert with check (follower_id = auth.uid());

drop policy if exists follows_delete_own on public.follows;
create policy follows_delete_own on public.follows
  for delete using (follower_id = auth.uid());

grant select, insert, delete on public.follows to authenticated;

-- ---------------------------------------------------------------------------
-- posts + likes + comments
-- ---------------------------------------------------------------------------

create table if not exists public.posts (
  id text primary key,
  author_id uuid not null references public.profiles (id) on delete cascade,
  body text not null default '',
  tag text,
  program_id text,
  workout_summary jsonb,
  created_at timestamptz not null default timezone('utc', now()),
  updated_at timestamptz not null default timezone('utc', now())
);

create index if not exists posts_author_idx on public.posts (author_id, created_at desc);
create index if not exists posts_created_idx on public.posts (created_at desc);

drop trigger if exists posts_set_updated_at on public.posts;
create trigger posts_set_updated_at
before update on public.posts
for each row execute function public.set_updated_at();

alter table public.posts enable row level security;

-- Authenticated users can read their own posts, posts from people they follow,
-- and public posts when viewing a profile.
drop policy if exists posts_select_feed_or_profile on public.posts;
create policy posts_select_feed_or_profile on public.posts
  for select using (auth.role() = 'authenticated');

drop policy if exists posts_insert_own on public.posts;
create policy posts_insert_own on public.posts
  for insert with check (author_id = auth.uid());

drop policy if exists posts_update_own on public.posts;
create policy posts_update_own on public.posts
  for update using (author_id = auth.uid()) with check (author_id = auth.uid());

drop policy if exists posts_delete_own on public.posts;
create policy posts_delete_own on public.posts
  for delete using (author_id = auth.uid());

grant select, insert, update, delete on public.posts to authenticated;

create table if not exists public.post_likes (
  post_id text not null references public.posts (id) on delete cascade,
  user_id uuid not null references public.profiles (id) on delete cascade,
  created_at timestamptz not null default timezone('utc', now()),
  primary key (post_id, user_id)
);

alter table public.post_likes enable row level security;

drop policy if exists post_likes_select_authenticated on public.post_likes;
create policy post_likes_select_authenticated on public.post_likes
  for select using (auth.role() = 'authenticated');

drop policy if exists post_likes_insert_own on public.post_likes;
create policy post_likes_insert_own on public.post_likes
  for insert with check (user_id = auth.uid());

drop policy if exists post_likes_delete_own on public.post_likes;
create policy post_likes_delete_own on public.post_likes
  for delete using (user_id = auth.uid());

grant select, insert, delete on public.post_likes to authenticated;

create table if not exists public.post_comments (
  id text primary key,
  post_id text not null references public.posts (id) on delete cascade,
  author_id uuid not null references public.profiles (id) on delete cascade,
  body text not null default '',
  reply_to text,
  created_at timestamptz not null default timezone('utc', now()),
  updated_at timestamptz not null default timezone('utc', now())
);

create index if not exists post_comments_post_idx on public.post_comments (post_id, created_at);

drop trigger if exists post_comments_set_updated_at on public.post_comments;
create trigger post_comments_set_updated_at
before update on public.post_comments
for each row execute function public.set_updated_at();

alter table public.post_comments enable row level security;

drop policy if exists post_comments_select_authenticated on public.post_comments;
create policy post_comments_select_authenticated on public.post_comments
  for select using (auth.role() = 'authenticated');

drop policy if exists post_comments_insert_own on public.post_comments;
create policy post_comments_insert_own on public.post_comments
  for insert with check (author_id = auth.uid());

drop policy if exists post_comments_update_own on public.post_comments;
create policy post_comments_update_own on public.post_comments
  for update using (author_id = auth.uid()) with check (author_id = auth.uid());

drop policy if exists post_comments_delete_own on public.post_comments;
create policy post_comments_delete_own on public.post_comments
  for delete using (author_id = auth.uid());

grant select, insert, update, delete on public.post_comments to authenticated;
