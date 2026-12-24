-- Forgely in-app notifications for likes, comments, follows, and new posts.
--
-- Run this after:
--   20261224000000_phase1.sql
--   20261224000001_phase1_social.sql
--   20261224000002_feed_photos_profile.sql
-- Safe to re-run: objects use IF NOT EXISTS / CREATE OR REPLACE / DROP POLICY IF EXISTS / DROP TRIGGER IF EXISTS.

-- ---------------------------------------------------------------------------
-- notifications
-- ---------------------------------------------------------------------------

create table if not exists public.notifications (
  id uuid primary key default gen_random_uuid(),
  recipient_id uuid not null references public.profiles (id) on delete cascade,
  actor_id uuid not null references public.profiles (id) on delete cascade,
  kind text not null,
  post_id text references public.posts (id) on delete cascade,
  comment_preview text,
  body text,
  read_at timestamptz,
  created_at timestamptz not null default timezone('utc', now()),
  constraint notifications_kind_check check (kind in ('like', 'comment', 'follow', 'post')),
  constraint notifications_no_self check (recipient_id <> actor_id)
);

create index if not exists notifications_recipient_created_idx
  on public.notifications (recipient_id, created_at desc);

create index if not exists notifications_recipient_unread_idx
  on public.notifications (recipient_id)
  where read_at is null;

alter table public.notifications enable row level security;

drop policy if exists notifications_select_own on public.notifications;
create policy notifications_select_own on public.notifications
  for select
  using (recipient_id = auth.uid());

drop policy if exists notifications_update_own on public.notifications;
create policy notifications_update_own on public.notifications
  for update
  using (recipient_id = auth.uid())
  with check (recipient_id = auth.uid());

revoke all on public.notifications from public;
grant select on public.notifications to authenticated;
grant update (read_at) on public.notifications to authenticated;

-- ---------------------------------------------------------------------------
-- Trigger helpers. Security definer so inserts succeed without a client grant.
-- ---------------------------------------------------------------------------

create or replace function public.notify_on_post_like()
returns trigger
language plpgsql
security definer
set search_path = public
as $$
declare
  owner uuid;
begin
  select p.author_id into owner
  from public.posts p
  where p.id = new.post_id;

  if owner is null or owner = new.user_id then
    return new;
  end if;

  insert into public.notifications (recipient_id, actor_id, kind, post_id)
  values (owner, new.user_id, 'like', new.post_id);

  return new;
end;
$$;

create or replace function public.notify_on_post_comment()
returns trigger
language plpgsql
security definer
set search_path = public
as $$
declare
  owner uuid;
  snippet text;
  collapsed text;
begin
  select p.author_id into owner
  from public.posts p
  where p.id = new.post_id;

  if owner is null or owner = new.author_id then
    return new;
  end if;

  collapsed := trim(both from regexp_replace(coalesce(new.body, ''), '\s+', ' ', 'g'));
  snippet := left(collapsed, 80);
  if char_length(collapsed) > 80 then
    snippet := snippet || '…';
  end if;

  insert into public.notifications (recipient_id, actor_id, kind, post_id, comment_preview, body)
  values (owner, new.author_id, 'comment', new.post_id, snippet, snippet);

  return new;
end;
$$;

create or replace function public.notify_on_follow()
returns trigger
language plpgsql
security definer
set search_path = public
as $$
begin
  if new.follower_id = new.following_id then
    return new;
  end if;

  insert into public.notifications (recipient_id, actor_id, kind)
  values (new.following_id, new.follower_id, 'follow');

  return new;
end;
$$;

create or replace function public.notify_on_new_post()
returns trigger
language plpgsql
security definer
set search_path = public
as $$
begin
  insert into public.notifications (recipient_id, actor_id, kind, post_id)
  select f.follower_id, new.author_id, 'post', new.id
  from public.follows f
  where f.following_id = new.author_id
    and f.follower_id <> new.author_id;

  return new;
end;
$$;

revoke all on function public.notify_on_post_like() from public;
revoke all on function public.notify_on_post_comment() from public;
revoke all on function public.notify_on_follow() from public;
revoke all on function public.notify_on_new_post() from public;

drop trigger if exists post_likes_notify on public.post_likes;
create trigger post_likes_notify
after insert on public.post_likes
for each row execute function public.notify_on_post_like();

drop trigger if exists post_comments_notify on public.post_comments;
create trigger post_comments_notify
after insert on public.post_comments
for each row execute function public.notify_on_post_comment();

drop trigger if exists follows_notify on public.follows;
create trigger follows_notify
after insert on public.follows
for each row execute function public.notify_on_follow();

drop trigger if exists posts_notify_followers on public.posts;
create trigger posts_notify_followers
after insert on public.posts
for each row execute function public.notify_on_new_post();
