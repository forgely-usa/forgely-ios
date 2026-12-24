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
