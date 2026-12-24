-- Forgely feed photos, public profile stats, and sharing flags.
--
-- Run this after 20261224000000_phase1.sql and 20261224000001_phase1_social.sql.
-- Safe to re-run: objects use IF NOT EXISTS / CREATE OR REPLACE / DROP POLICY IF EXISTS.

-- ---------------------------------------------------------------------------
-- posts.image_path  (Storage object path, not image bytes)
-- ---------------------------------------------------------------------------

alter table public.posts
  add column if not exists image_path text;

-- ---------------------------------------------------------------------------
-- profiles.share_stats  (public Stats tab). Default on so existing profiles
-- show PRs and recent activity until the lifter turns sharing off.
-- ---------------------------------------------------------------------------

alter table public.profiles
  add column if not exists share_stats boolean not null default true;

-- ---------------------------------------------------------------------------
-- Storage bucket for feed photos. Public read so followers can load images.
-- Writes stay limited to the signed-in owner's folder: {user_id}/{post_id}.jpg
-- ---------------------------------------------------------------------------

insert into storage.buckets (id, name, public, file_size_limit, allowed_mime_types)
values (
  'post-photos',
  'post-photos',
  true,
  5242880,
  array['image/jpeg', 'image/jpg']
)
on conflict (id) do update
set
  public = excluded.public,
  file_size_limit = excluded.file_size_limit,
  allowed_mime_types = excluded.allowed_mime_types;

drop policy if exists post_photos_public_read on storage.objects;
create policy post_photos_public_read on storage.objects
  for select
  using (bucket_id = 'post-photos');

drop policy if exists post_photos_insert_own on storage.objects;
create policy post_photos_insert_own on storage.objects
  for insert
  to authenticated
  with check (
    bucket_id = 'post-photos'
    and split_part(name, '/', 1) = auth.uid()::text
  );

drop policy if exists post_photos_update_own on storage.objects;
create policy post_photos_update_own on storage.objects
  for update
  to authenticated
  using (
    bucket_id = 'post-photos'
    and split_part(name, '/', 1) = auth.uid()::text
  )
  with check (
    bucket_id = 'post-photos'
    and split_part(name, '/', 1) = auth.uid()::text
  );

drop policy if exists post_photos_delete_own on storage.objects;
create policy post_photos_delete_own on storage.objects
  for delete
  to authenticated
  using (
    bucket_id = 'post-photos'
    and split_part(name, '/', 1) = auth.uid()::text
  );

-- ---------------------------------------------------------------------------
-- Public stats for a profile. Honors share_stats. Never returns body weight,
-- height, or other private metrics. Owner can always read their own stats.
-- ---------------------------------------------------------------------------

create or replace function public.public_profile_stats(target uuid)
returns jsonb
language plpgsql
security definer
set search_path = public
as $$
declare
  share boolean;
  result jsonb;
begin
  if target is null then
    return jsonb_build_object('shared', false);
  end if;

  select coalesce(p.share_stats, true)
    into share
  from public.profiles p
  where p.id = target;

  if share is null then
    return jsonb_build_object('shared', false);
  end if;

  if share = false and (auth.uid() is distinct from target) then
    return jsonb_build_object('shared', false);
  end if;

  select jsonb_build_object(
    'shared', true,
    'sessions', (
      select count(*)::int
      from public.workout_logs w
      where w.user_id = target
        and w.completed = true
        and coalesce(w.seeded, false) = false
    ),
    'cardio', (
      select count(*)::int
      from public.cardio_logs c
      where c.user_id = target
    ),
    'prs', coalesce((
      select jsonb_agg(pr_row.item order by pr_row.updated_at desc)
      from (
        select
          jsonb_build_object(
            'id', coalesce(m.payload->>'id', m.id),
            'exercise', coalesce(m.payload->>'exercise', ''),
            'weight', coalesce((m.payload->>'weight')::double precision, 0),
            'reps', coalesce((m.payload->>'reps')::int, 0),
            'detail', coalesce(m.payload->>'detail', '')
          ) as item,
          m.updated_at
        from public.body_metrics m
        where m.user_id = target
          and m.kind = 'pr'
          and coalesce(m.payload->>'exercise', '') <> ''
        order by m.updated_at desc
        limit 12
      ) pr_row
    ), '[]'::jsonb),
    'activity', coalesce((
      select jsonb_agg(act.item order by act.sort_at desc)
      from (
        (
          select
            jsonb_build_object(
              'id', w.id,
              'kind', 'workout',
              'title', 'Session',
              'detail', w.program_id,
              'at', coalesce(w.completed_at, extract(epoch from w.updated_at) * 1000)
            ) as item,
            coalesce(w.completed_at, extract(epoch from w.updated_at) * 1000) as sort_at
          from public.workout_logs w
          where w.user_id = target
            and w.completed = true
            and coalesce(w.seeded, false) = false
          order by w.updated_at desc
          limit 8
        )
        union all
        (
          select
            jsonb_build_object(
              'id', c.id,
              'kind', 'cardio',
              'title', c.activity,
              'detail', trim(both from concat_ws(' · ',
                case when c.duration_min is not null then (round(c.duration_min::numeric, 0)::text || ' min') end,
                case when c.distance is not null then (round(c.distance::numeric, 1)::text || ' mi') end
              )),
              'at', extract(epoch from c.updated_at) * 1000
            ) as item,
            extract(epoch from c.updated_at) * 1000 as sort_at
          from public.cardio_logs c
          where c.user_id = target
          order by c.updated_at desc
          limit 8
        )
      ) act
    ), '[]'::jsonb)
  ) into result;

  return result;
end;
$$;

revoke all on function public.public_profile_stats(uuid) from public;
grant execute on function public.public_profile_stats(uuid) to anon, authenticated;

-- ---------------------------------------------------------------------------
-- Followed-feed and public-profile reads. Phase 1 required a signed-in JWT
-- (`auth.role() = 'authenticated'`). If that check failed, Feed and profile
-- Posts came back empty even though follows themselves worked.
-- ---------------------------------------------------------------------------

grant select on public.posts to anon, authenticated;
grant select on public.post_likes to anon, authenticated;
grant select on public.post_comments to anon, authenticated;
grant select on public.follows to anon, authenticated;

drop policy if exists posts_select_feed_or_profile on public.posts;
create policy posts_select_feed_or_profile on public.posts
  for select using (true);

drop policy if exists post_likes_select_authenticated on public.post_likes;
create policy post_likes_select_authenticated on public.post_likes
  for select using (true);

drop policy if exists post_comments_select_authenticated on public.post_comments;
create policy post_comments_select_authenticated on public.post_comments
  for select using (true);

drop policy if exists follows_select_authenticated on public.follows;
create policy follows_select_authenticated on public.follows
  for select using (true);

-- Upsert needs UPDATE as well as INSERT. Keep both tied to the signed-in author.
drop policy if exists posts_insert_own on public.posts;
create policy posts_insert_own on public.posts
  for insert with check (author_id = auth.uid());

drop policy if exists posts_update_own on public.posts;
create policy posts_update_own on public.posts
  for update using (author_id = auth.uid()) with check (author_id = auth.uid());

-- Make sure a profile row exists before a post insert hits the author_id FK.
create or replace function public.ensure_own_profile()
returns void
language plpgsql
security definer
set search_path = public
as $$
declare
  uid uuid := auth.uid();
begin
  if uid is null then
    raise exception 'Not signed in';
  end if;
  insert into public.profiles (id, display_name, handle, updated_at)
  values (
    uid,
    '',
    'user-' || substr(replace(uid::text, '-', ''), 1, 10),
    timezone('utc', now())
  )
  on conflict (id) do nothing;
end;
$$;

revoke all on function public.ensure_own_profile() from public;
grant execute on function public.ensure_own_profile() to authenticated;

create or replace function public.publish_feed_post(
  post_id text,
  post_body text,
  post_tag text default null,
  post_program_id text default null,
  post_image_path text default null,
  post_workout_summary jsonb default null
)
returns void
language plpgsql
security definer
set search_path = public
as $$
declare
  uid uuid := auth.uid();
begin
  if uid is null then
    raise exception 'Not signed in';
  end if;
  perform public.ensure_own_profile();
  insert into public.posts (id, author_id, body, tag, program_id, image_path, workout_summary, created_at, updated_at)
  values (
    post_id,
    uid,
    coalesce(post_body, ''),
    post_tag,
    post_program_id,
    post_image_path,
    post_workout_summary,
    timezone('utc', now()),
    timezone('utc', now())
  )
  on conflict (id) do update
    set body = excluded.body,
        tag = excluded.tag,
        program_id = excluded.program_id,
        image_path = coalesce(excluded.image_path, public.posts.image_path),
        workout_summary = coalesce(excluded.workout_summary, public.posts.workout_summary),
        updated_at = timezone('utc', now())
    where public.posts.author_id = uid;
end;
$$;

revoke all on function public.publish_feed_post(text, text, text, text, text, jsonb) from public;
grant execute on function public.publish_feed_post(text, text, text, text, text, jsonb) to authenticated;
