-- Run this BEFORE (re-)running supabase/community_platform.sql.
-- Safe to run any number of times. It only adds a column when it's missing —
-- it never touches a table/column that already has the right shape.
--
-- Why this is needed: community_platform.sql uses `create table if not
-- exists`, so if any of these tables were already created earlier (e.g. a
-- previous partial run that failed midway) without a department_id column,
-- the CREATE TABLE step silently does nothing and the later `create policy`
-- statements that reference department_id fail with:
--   ERROR: 42703: column "department_id" does not exist

alter table if exists public.user_roles
  add column if not exists department_id uuid references public.departments(id) on delete set null;

alter table if exists public.member_access
  add column if not exists department_id uuid references public.departments(id) on delete set null;

alter table if exists public.community_identity_audit
  add column if not exists department_id uuid references public.departments(id) on delete set null;

alter table if exists public.community_applications
  add column if not exists department_id uuid references public.departments(id) on delete restrict;

alter table if exists public.department_group_chats
  add column if not exists department_id uuid references public.departments(id) on delete cascade;

alter table if exists public.community_posts
  add column if not exists department_id uuid references public.departments(id) on delete set null;

alter table if exists public.community_groups
  add column if not exists department_id uuid references public.departments(id) on delete set null;

alter table if exists public.community_events
  add column if not exists department_id uuid references public.departments(id) on delete set null;

alter table if exists public.community_announcements
  add column if not exists department_id uuid references public.departments(id) on delete set null;

alter table if exists public.community_content_audit
  add column if not exists department_id uuid references public.departments(id) on delete set null;

-- department_group_chats.department_id is meant to be unique (one group per
-- department). If the table doesn't exist yet, community_platform.sql's own
-- CREATE TABLE already declares it unique inline, so there's nothing to do
-- here. Only patch it if the table already exists without that constraint.
do $$ begin
  if to_regclass('public.department_group_chats') is not null then
    if not exists (
      select 1 from pg_constraint
      where conrelid = 'public.department_group_chats'::regclass
        and contype = 'u'
        and conkey = (
          select array_agg(attnum) from pg_attribute
          where attrelid = 'public.department_group_chats'::regclass
            and attname = 'department_id'
        )
    ) then
      alter table public.department_group_chats
        add constraint department_group_chats_department_id_key unique (department_id);
    end if;
  end if;
end $$;
