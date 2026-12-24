-- Forgely Backend Phase 1
-- Idempotent schema + Row-Level Security for profiles, programs, logs, metrics,
-- and a Phase 2 entitlements placeholder (StoreKit 2 + Stripe Connect).
--
-- Run this once in the Supabase SQL Editor after creating the project.
-- Safe to re-run: objects use IF NOT EXISTS / CREATE OR REPLACE / DROP POLICY IF EXISTS.

create extension if not exists "pgcrypto";

-- ---------------------------------------------------------------------------
-- Helpers
-- ---------------------------------------------------------------------------

create or replace function public.set_updated_at()
returns trigger
language plpgsql
as $$
begin
  new.updated_at = timezone('utc', now());
  return new;
end;
$$;

-- ---------------------------------------------------------------------------
-- profiles  (1:1 with auth.users)
-- ---------------------------------------------------------------------------

create table if not exists public.profiles (
  id uuid primary key references auth.users (id) on delete cascade,
  handle text unique,
  display_name text not null default '',
  bio text not null default '',
  height_cm double precision,
  weight_kg double precision,
  gender text,
  experience text,
  goals jsonb not null default '[]'::jsonb,
  equipment text,
  weekly_frequency integer,
  is_creator boolean not null default false,
  accent text,
  appearance text,
  active_program_id text,
  current_week integer not null default 1,
  week_schedule jsonb not null default '[0,1,2,3,4,5,6]'::jsonb,
  week_anchor text not null default '',
  diet text,
  allergies jsonb not null default '[]'::jsonb,
  units text,
  photos_private boolean not null default true,
  onboarded boolean not null default false,
  -- Catch-all for meals, grocery, notifications, owned/joined programs, feed prefs,
  -- creator studio fields, and other AppState that is not split into its own table.
  extra jsonb not null default '{}'::jsonb,
  updated_at timestamptz not null default timezone('utc', now())
);

create index if not exists profiles_handle_idx on public.profiles (handle);

drop trigger if exists profiles_set_updated_at on public.profiles;
create trigger profiles_set_updated_at
before update on public.profiles
for each row execute function public.set_updated_at();

-- Auto-create a profile row when a user signs up.
create or replace function public.handle_new_user()
returns trigger
language plpgsql
security definer
set search_path = public
as $$
declare
  generated_handle text;
begin
  generated_handle := 'user-' || substr(replace(new.id::text, '-', ''), 1, 10);
  insert into public.profiles (id, display_name, handle, updated_at)
  values (
    new.id,
    coalesce(new.raw_user_meta_data->>'full_name', new.raw_user_meta_data->>'name', ''),
    generated_handle,
    timezone('utc', now())
  )
  on conflict (id) do nothing;
  return new;
end;
$$;

drop trigger if exists on_auth_user_created on auth.users;
create trigger on_auth_user_created
after insert on auth.users
for each row execute function public.handle_new_user();

-- ---------------------------------------------------------------------------
-- programs  (user-created / published). days + meals live in JSONB so a
-- program round-trips as one document. price_cents is ready for Phase 2 IAP.
-- ---------------------------------------------------------------------------

create table if not exists public.programs (
  id text primary key,
  owner_id uuid not null references public.profiles (id) on delete cascade,
  title text not null default '',
  tagline text not null default '',
  description text not null default '',
  visibility text not null default 'private' check (visibility in ('private', 'unlisted', 'public')),
  is_public boolean not null default false,
  published boolean not null default false,
  price_cents integer not null default 0 check (price_cents >= 0),
  metadata jsonb not null default '{}'::jsonb,
  days jsonb not null default '[]'::jsonb,
  meals jsonb not null default '[]'::jsonb,
  extra_recipes jsonb not null default '[]'::jsonb,
  draft jsonb not null default '{}'::jsonb,
  updated_at timestamptz not null default timezone('utc', now())
);

create index if not exists programs_owner_idx on public.programs (owner_id);
create index if not exists programs_public_idx on public.programs (is_public) where is_public = true;

drop trigger if exists programs_set_updated_at on public.programs;
create trigger programs_set_updated_at
before update on public.programs
for each row execute function public.set_updated_at();

-- ---------------------------------------------------------------------------
-- workout_logs
-- ---------------------------------------------------------------------------

create table if not exists public.workout_logs (
  id text primary key,
  user_id uuid not null references public.profiles (id) on delete cascade,
  program_id text not null,
  week integer not null,
  day_index integer not null,
  session_key text not null,
  sets jsonb not null default '{}'::jsonb,
  completed boolean not null default false,
  seeded boolean,
  started_at double precision,
  completed_at double precision,
  est_calories integer,
  updated_at timestamptz not null default timezone('utc', now()),
  unique (user_id, session_key)
);

create index if not exists workout_logs_user_idx on public.workout_logs (user_id);

drop trigger if exists workout_logs_set_updated_at on public.workout_logs;
create trigger workout_logs_set_updated_at
before update on public.workout_logs
for each row execute function public.set_updated_at();

-- ---------------------------------------------------------------------------
-- cardio_logs
-- ---------------------------------------------------------------------------

create table if not exists public.cardio_logs (
  id text primary key,
  user_id uuid not null references public.profiles (id) on delete cascade,
  date text not null,
  session_key text,
  activity text not null,
  duration_min double precision not null,
  distance double precision,
  incline double precision,
  speed double precision,
  notes text not null default '',
  est_calories integer,
  updated_at timestamptz not null default timezone('utc', now())
);

create index if not exists cardio_logs_user_idx on public.cardio_logs (user_id);

drop trigger if exists cardio_logs_set_updated_at on public.cardio_logs;
create trigger cardio_logs_set_updated_at
before update on public.cardio_logs
for each row execute function public.set_updated_at();

-- ---------------------------------------------------------------------------
-- exercise_orders
-- ---------------------------------------------------------------------------

create table if not exists public.exercise_orders (
  user_id uuid not null references public.profiles (id) on delete cascade,
  program_id text not null,
  slot integer not null,
  exercise_ids jsonb not null default '[]'::jsonb,
  updated_at timestamptz not null default timezone('utc', now()),
  primary key (user_id, program_id, slot)
);

drop trigger if exists exercise_orders_set_updated_at on public.exercise_orders;
create trigger exercise_orders_set_updated_at
before update on public.exercise_orders
for each row execute function public.set_updated_at();

-- ---------------------------------------------------------------------------
-- body_metrics  (weight history, lift logs, PRs)
-- ---------------------------------------------------------------------------

create table if not exists public.body_metrics (
  id text primary key,
  user_id uuid not null references public.profiles (id) on delete cascade,
  kind text not null check (kind in ('weight', 'lift', 'pr')),
  recorded_on text,
  payload jsonb not null default '{}'::jsonb,
  updated_at timestamptz not null default timezone('utc', now())
);

create index if not exists body_metrics_user_idx on public.body_metrics (user_id);

drop trigger if exists body_metrics_set_updated_at on public.body_metrics;
create trigger body_metrics_set_updated_at
before update on public.body_metrics
for each row execute function public.set_updated_at();

-- ---------------------------------------------------------------------------
-- entitlements  (Phase 2 placeholder: StoreKit 2 + Stripe Connect)
-- The iOS app does not write purchases in Phase 1. Checkout still records the
-- unlock locally. Phase 2 can insert a row after a verified StoreKit transaction
-- or a Stripe Connect payment, then gate paid programs from this table.
-- ---------------------------------------------------------------------------

create table if not exists public.entitlements (
  id uuid primary key default gen_random_uuid(),
  user_id uuid not null references public.profiles (id) on delete cascade,
  program_id text not null,
  source text not null default 'grant' check (source in ('grant', 'owner', 'storekit', 'stripe', 'promo')),
  status text not null default 'active' check (status in ('active', 'revoked', 'expired', 'pending')),
  storekit_transaction_id text,
  storekit_original_transaction_id text,
  stripe_payment_intent text,
  stripe_account_id text,
  expires_at timestamptz,
  updated_at timestamptz not null default timezone('utc', now()),
  unique (user_id, program_id, source)
);

create index if not exists entitlements_user_idx on public.entitlements (user_id);

drop trigger if exists entitlements_set_updated_at on public.entitlements;
create trigger entitlements_set_updated_at
before update on public.entitlements
for each row execute function public.set_updated_at();

comment on table public.entitlements is
  'Phase 2: StoreKit 2 purchases and Stripe Connect creator payouts. Phase 1 leaves writes to a later billing service.';

-- ---------------------------------------------------------------------------
-- Account deletion (App Store Guideline 5.1.1(v))
-- Cascades through profiles → programs, logs, metrics, entitlements.
-- ---------------------------------------------------------------------------

create or replace function public.delete_own_account()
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
  delete from auth.users where id = uid;
end;
$$;

revoke all on function public.delete_own_account() from public;
grant execute on function public.delete_own_account() to authenticated;

-- ---------------------------------------------------------------------------
-- Row-Level Security
-- ---------------------------------------------------------------------------

alter table public.profiles enable row level security;
alter table public.programs enable row level security;
alter table public.workout_logs enable row level security;
alter table public.cardio_logs enable row level security;
alter table public.exercise_orders enable row level security;
alter table public.body_metrics enable row level security;
alter table public.entitlements enable row level security;

-- profiles: each user reads and writes only their own row.
drop policy if exists profiles_select_own on public.profiles;
create policy profiles_select_own on public.profiles
  for select using (id = auth.uid());

drop policy if exists profiles_insert_own on public.profiles;
create policy profiles_insert_own on public.profiles
  for insert with check (id = auth.uid());

drop policy if exists profiles_update_own on public.profiles;
create policy profiles_update_own on public.profiles
  for update using (id = auth.uid()) with check (id = auth.uid());

drop policy if exists profiles_delete_own on public.profiles;
create policy profiles_delete_own on public.profiles
  for delete using (id = auth.uid());

-- programs: owners manage their rows; anyone (including signed-out) can read public programs.
drop policy if exists programs_select_own_or_public on public.programs;
create policy programs_select_own_or_public on public.programs
  for select using (is_public = true or owner_id = auth.uid());

drop policy if exists programs_insert_own on public.programs;
create policy programs_insert_own on public.programs
  for insert with check (owner_id = auth.uid());

drop policy if exists programs_update_own on public.programs;
create policy programs_update_own on public.programs
  for update using (owner_id = auth.uid()) with check (owner_id = auth.uid());

drop policy if exists programs_delete_own on public.programs;
create policy programs_delete_own on public.programs
  for delete using (owner_id = auth.uid());

-- Private training data: owner only.
drop policy if exists workout_logs_own on public.workout_logs;
create policy workout_logs_own on public.workout_logs
  for all using (user_id = auth.uid()) with check (user_id = auth.uid());

drop policy if exists cardio_logs_own on public.cardio_logs;
create policy cardio_logs_own on public.cardio_logs
  for all using (user_id = auth.uid()) with check (user_id = auth.uid());

drop policy if exists exercise_orders_own on public.exercise_orders;
create policy exercise_orders_own on public.exercise_orders
  for all using (user_id = auth.uid()) with check (user_id = auth.uid());

drop policy if exists body_metrics_own on public.body_metrics;
create policy body_metrics_own on public.body_metrics
  for all using (user_id = auth.uid()) with check (user_id = auth.uid());

-- Entitlements: the signed-in user can read their own rows. Writes stay closed
-- until Phase 2 verifies StoreKit / Stripe on the server (service role).
drop policy if exists entitlements_select_own on public.entitlements;
create policy entitlements_select_own on public.entitlements
  for select using (user_id = auth.uid());

-- Grants: anon can read public programs; authenticated users use RLS above.
grant usage on schema public to anon, authenticated;
grant select on public.programs to anon, authenticated;
grant select, insert, update, delete on public.profiles to authenticated;
grant select, insert, update, delete on public.programs to authenticated;
grant select, insert, update, delete on public.workout_logs to authenticated;
grant select, insert, update, delete on public.cardio_logs to authenticated;
grant select, insert, update, delete on public.exercise_orders to authenticated;
grant select, insert, update, delete on public.body_metrics to authenticated;
grant select on public.entitlements to authenticated;
