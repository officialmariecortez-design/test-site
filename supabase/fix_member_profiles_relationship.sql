-- Fixes: "Could not find a relationship between 'member_access' and
-- 'member_profiles' in the schema cache" and the same error for 'user_roles'.
--
-- Why: PostgREST (Supabase's API layer) can only auto-embed a nested select
-- like .select('*, member_profiles(...)') when there's an actual foreign key
-- between the two tables. member_access, user_roles, and member_profiles
-- each reference auth.users(id) independently — there's no FK directly
-- between them — so PostgREST has no join path to use.
--
-- Fix: add that FK. Since api/community.js and api/community-application.js
-- both create the member_access row *before* the member_profiles row, a
-- plain FK would break those existing writes (the member_profiles row
-- wouldn't exist yet at insert time). A BEFORE INSERT trigger closes that
-- gap by creating a placeholder profile first, so the FK is always
-- satisfied no matter which table gets written to first.
--
-- Safe to run more than once.

-- 1. Backfill: create a placeholder profile for any existing member_access /
--    user_roles row that doesn't have one yet (this covers accounts you've
--    already granted access to, e.g. via the Community Members screen).
insert into public.member_profiles (user_id, full_name)
select ma.user_id, coalesce(u.raw_user_meta_data->>'full_name', split_part(u.email,'@',1), 'New member')
from public.member_access ma
join auth.users u on u.id = ma.user_id
left join public.member_profiles mp on mp.user_id = ma.user_id
where mp.user_id is null
on conflict (user_id) do nothing;

insert into public.member_profiles (user_id, full_name)
select ur.user_id, coalesce(u.raw_user_meta_data->>'full_name', split_part(u.email,'@',1), 'New member')
from public.user_roles ur
join auth.users u on u.id = ur.user_id
left join public.member_profiles mp on mp.user_id = ur.user_id
where mp.user_id is null
on conflict (user_id) do nothing;

-- 2. Trigger: auto-create a placeholder profile whenever a new
--    member_access or user_roles row is inserted for a user who doesn't
--    have one yet. Runs BEFORE INSERT so the profile exists before the FK
--    (added in step 3) is checked.
create or replace function public.ensure_member_profile()
returns trigger
language plpgsql security definer set search_path = public as $$
begin
  insert into public.member_profiles (user_id, full_name)
  select new.user_id, coalesce(u.raw_user_meta_data->>'full_name', split_part(u.email,'@',1), 'New member')
  from auth.users u where u.id = new.user_id
  on conflict (user_id) do nothing;
  return new;
end;
$$;

drop trigger if exists trg_ensure_member_profile_on_access on public.member_access;
create trigger trg_ensure_member_profile_on_access
before insert on public.member_access
for each row execute function public.ensure_member_profile();

drop trigger if exists trg_ensure_member_profile_on_role on public.user_roles;
create trigger trg_ensure_member_profile_on_role
before insert on public.user_roles
for each row execute function public.ensure_member_profile();

-- 3. The actual foreign keys PostgREST needs to see the relationship.
do $$ begin
  alter table public.member_access
    add constraint member_access_member_profiles_fkey
    foreign key (user_id) references public.member_profiles(user_id) on delete cascade;
exception when duplicate_object then null; end $$;

do $$ begin
  alter table public.user_roles
    add constraint user_roles_member_profiles_fkey
    foreign key (user_id) references public.member_profiles(user_id) on delete cascade;
exception when duplicate_object then null; end $$;

-- 4. Tell PostgREST to refresh its cached schema now, rather than waiting
--    for its normal refresh interval.
select pg_notify('pgrst', 'reload schema');
