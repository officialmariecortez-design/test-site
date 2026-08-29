-- =========================================================
-- Atlas Tracking — clean, idempotent admin setup
-- Safe to run even after previous partial/failed attempts.
-- Run this ONCE in Supabase SQL Editor, then log out/in on the
-- Vercel deployment.
-- =========================================================

begin;

-- ---------- 1. profiles table (create if missing, patch if not) ----------
create table if not exists public.profiles (
  id         uuid primary key references auth.users(id) on delete cascade,
  full_name  text,
  role       text not null default 'customer',
  created_at timestamptz default now()
);

alter table public.profiles add column if not exists role text not null default 'customer';
alter table public.profiles add column if not exists full_name text;
alter table public.profiles add column if not exists created_at timestamptz default now();

-- Constrain role to known values (drop old constraint first so this is repeatable)
alter table public.profiles drop constraint if exists profiles_role_check;
alter table public.profiles add constraint profiles_role_check check (role in ('customer','admin'));

-- ---------- 2. Auto-create a profile row on every new signup ----------
create or replace function public.handle_new_user()
returns trigger
language plpgsql
security definer
set search_path = public
as $$
begin
  insert into public.profiles (id, full_name)
  values (new.id, new.raw_user_meta_data->>'full_name')
  on conflict (id) do nothing;
  return new;
end;
$$;

drop trigger if exists on_auth_user_created on auth.users;
create trigger on_auth_user_created
  after insert on auth.users
  for each row execute function public.handle_new_user();

-- ---------- 3. Backfill profiles for any existing users missing one ----------
insert into public.profiles (id, full_name)
select u.id, u.raw_user_meta_data->>'full_name'
from auth.users u
left join public.profiles p on p.id = u.id
where p.id is null;

-- ---------- 4. is_admin() ----------
create or replace function public.is_admin()
returns boolean
language sql
stable
security definer
set search_path = public
as $$
  select exists (
    select 1 from public.profiles
    where id = auth.uid() and role = 'admin'
  );
$$;

revoke all on function public.is_admin() from public;
grant execute on function public.is_admin() to authenticated;

-- ---------- 5. RLS ----------
alter table public.profiles enable row level security;
drop policy if exists "Users can read own profile" on public.profiles;
create policy "Users can read own profile"
on public.profiles for select to authenticated
using (id = auth.uid());

alter table public.shipments enable row level security;
drop policy if exists "Admins can read all shipments" on public.shipments;
create policy "Admins can read all shipments"
on public.shipments for select to authenticated
using (public.is_admin());

drop policy if exists "Admins can update shipments" on public.shipments;
create policy "Admins can update shipments"
on public.shipments for update to authenticated
using (public.is_admin())
with check (public.is_admin());

alter table public.tracking_events enable row level security;
drop policy if exists "Admins can read all tracking events" on public.tracking_events;
create policy "Admins can read all tracking events"
on public.tracking_events for select to authenticated
using (public.is_admin());

drop policy if exists "Admins can create tracking events" on public.tracking_events;
create policy "Admins can create tracking events"
on public.tracking_events for insert to authenticated
with check (public.is_admin());

-- ---------- 6. Promote your account to admin ----------
-- REQUIRED: replace the email below with the one you log in with.
update public.profiles
set role = 'admin'
where id = (select id from auth.users where email = 'YOUR_EMAIL_HERE');

commit;

-- ---------- Verify ----------
-- Run this separately after the block above commits:
-- select p.id, u.email, p.role from public.profiles p
-- join auth.users u on u.id = p.id
-- where u.email = 'YOUR_EMAIL_HERE';
