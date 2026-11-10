-- 01_profiles.sql
-- Jibonge: profiles table, RLS, signup trigger and username availability check.
-- Run this first, then 02_messaging.sql.

-- ============================================================
-- 1. Profiles table and Row Level Security
-- ============================================================
create table public.profiles (
  id uuid primary key references auth.users (id) on delete cascade,
  username text not null,
  display_name text not null,
  bio text,
  avatar_color text not null default 'coral',
  created_at timestamptz not null default now(),
  constraint username_format check (username ~ '^[a-z0-9_]{3,20}$')
);

-- Case-insensitive uniqueness: "Sam" and "sam" can't both exist
create unique index profiles_username_unique
  on public.profiles (lower(username));

alter table public.profiles enable row level security;

-- Any signed-in user can read profiles (needed for search)
create policy "Profiles are readable by signed-in users"
  on public.profiles for select
  to authenticated
  using (true);

-- Users can update only their own profile
create policy "Users can update their own profile"
  on public.profiles for update
  to authenticated
  using (auth.uid() = id)
  with check (auth.uid() = id);

-- ============================================================
-- 2. Signup trigger: creates a profile row for every new auth user
-- ============================================================
create or replace function public.handle_new_user()
returns trigger
language plpgsql
security definer
set search_path = ''
as $$
declare
  new_username text;
begin
  new_username := lower(trim(new.raw_user_meta_data ->> 'username'));

  insert into public.profiles (id, username, display_name)
  values (
    new.id,
    new_username,
    coalesce(nullif(trim(new.raw_user_meta_data ->> 'display_name'), ''), new_username)
  );

  return new;
end;
$$;

create trigger on_auth_user_created
  after insert on auth.users
  for each row execute function public.handle_new_user();

-- ============================================================
-- 3. Availability check: lets the Sign up screen ask "is this username free?"
-- ============================================================
create or replace function public.is_username_available(check_username text)
returns boolean
language sql
stable
security definer
set search_path = ''
as $$
  select not exists (
    select 1
    from public.profiles
    where lower(username) = lower(trim(check_username))
  );
$$;

grant execute on function public.is_username_available(text) to anon, authenticated;
