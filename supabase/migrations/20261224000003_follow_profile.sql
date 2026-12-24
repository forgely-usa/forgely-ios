-- Forgely follow writes that work before the first full cloud sync.
--
-- follows.follower_id references public.profiles(id). If the signed-in user
-- has not synced yet, a raw insert fails with a foreign-key error and the
-- Follow button snaps back. These helpers create the caller's profile row
-- first, then insert the follow. Safe to re-run.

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

create or replace function public.follow_user(target uuid)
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
  if target is null or target = uid then
    raise exception 'Cannot follow that account';
  end if;
  perform public.ensure_own_profile();
  if not exists (select 1 from public.profiles p where p.id = target) then
    raise exception 'That profile is not available';
  end if;
  insert into public.follows (follower_id, following_id)
  values (uid, target)
  on conflict (follower_id, following_id) do nothing;
end;
$$;

revoke all on function public.follow_user(uuid) from public;
grant execute on function public.follow_user(uuid) to authenticated;

grant select, insert, delete on public.follows to authenticated;

drop policy if exists follows_insert_own on public.follows;
create policy follows_insert_own on public.follows
  for insert with check (follower_id = auth.uid());

drop policy if exists follows_delete_own on public.follows;
create policy follows_delete_own on public.follows
  for delete using (follower_id = auth.uid());
