-- =============================================================================
-- TCC Community Platform — consolidated schema
-- Run once, after schema.sql, tcc_v8_safe_migration.sql, and fix_permissions.sql.
--
-- This is a single, final-state file rather than the incremental history it
-- was developed as. Several bugs were found and fixed along the way; those
-- fixes are baked directly into the table definitions below rather than
-- replayed as separate ALTERs, since this is written for a fresh install:
--   - user_roles.department_id and its role check (admin/department_head)
--     are part of the table from the start (originally added later, in a
--     patch, after department heads were designed).
--   - community_notifications has its final columns (link, metadata) and
--     full `kind` constraint from the start (an earlier migration created
--     an incompatible narrower version that a later migration had to
--     patch around).
--   - community_connections is the only member-connections table. An
--     earlier, parallel `connections` table existed at one point and was
--     fully retired in favor of this one — it's not created here at all.
-- =============================================================================

create extension if not exists pgcrypto;

-- ---------------------------------------------------------------------------
-- Admin roles (site admins + department heads)
-- ---------------------------------------------------------------------------
create table if not exists public.user_roles(
  user_id uuid primary key references auth.users(id) on delete cascade,
  role text not null default 'admin' check (role in ('admin','department_head')),
  department_id uuid references public.departments(id) on delete set null,
  created_at timestamptz not null default now()
);
create index if not exists user_roles_department_role_idx on public.user_roles(department_id, role);

alter table public.user_roles enable row level security;
create or replace function public.is_tcc_admin() returns boolean
language sql stable security definer set search_path=public as $$
  select exists(select 1 from public.user_roles where user_id=auth.uid() and role='admin');
$$;
revoke all on function public.is_tcc_admin() from public;
grant execute on function public.is_tcc_admin() to authenticated;

drop policy if exists "tcc admin read own role" on public.user_roles;
create policy "tcc admin read own role" on public.user_roles for select to authenticated using(user_id=auth.uid());
drop policy if exists "tcc admins manage roles" on public.user_roles;
create policy "tcc admins manage roles" on public.user_roles for all to authenticated using(public.is_tcc_admin()) with check(public.is_tcc_admin());

-- ---------------------------------------------------------------------------
-- Member profiles & access (who's allowed into the Community area at all)
-- ---------------------------------------------------------------------------
create table if not exists public.member_profiles(
  user_id uuid primary key references auth.users(id) on delete cascade,
  full_name text not null,
  username text unique,
  avatar_url text,
  bio text,
  last_seen_at timestamptz,
  created_at timestamptz not null default now(),
  updated_at timestamptz not null default now()
);

create table if not exists public.member_access(
  user_id uuid primary key references auth.users(id) on delete cascade,
  department_id uuid references public.departments(id) on delete set null,
  status text not null default 'pending' check(status in ('pending','active','suspended','revoked')),
  identity_status text not null default 'pending' check(identity_status in ('pending','verified','suspended','revoked')),
  member_reference text,
  granted_by uuid references auth.users(id) on delete set null,
  granted_at timestamptz,
  verified_by uuid references auth.users(id) on delete set null,
  verified_at timestamptz,
  verification_note text,
  created_at timestamptz not null default now(),
  updated_at timestamptz not null default now()
);
create index if not exists member_access_department_idx on public.member_access(department_id,status);
create index if not exists member_access_status_created_idx on public.member_access(status, created_at desc);
create unique index if not exists member_access_member_reference_uidx on public.member_access(member_reference) where member_reference is not null;

-- Auto-generate a human-readable member reference (TCC-000001, ...) on insert.
create sequence if not exists public.tcc_member_reference_seq;
create or replace function public.generate_member_reference()
returns trigger language plpgsql security definer set search_path=public as $$
begin
  if new.member_reference is null then
    new.member_reference := 'TCC-' || lpad(nextval('public.tcc_member_reference_seq')::text,6,'0');
  end if;
  return new;
end;
$$;
drop trigger if exists trg_member_reference on public.member_access;
create trigger trg_member_reference before insert on public.member_access for each row execute function public.generate_member_reference();

create table if not exists public.community_identity_audit(
  id uuid primary key default gen_random_uuid(),
  user_id uuid references auth.users(id) on delete set null,
  actor_id uuid references auth.users(id) on delete set null,
  action text not null check(action in ('provisioned','verified','suspended','reactivated','revoked','profile_updated','application_approved','application_rejected')),
  department_id uuid references public.departments(id) on delete set null,
  note text,
  created_at timestamptz not null default now()
);
create index if not exists community_identity_audit_user_idx on public.community_identity_audit(user_id,created_at desc);
create index if not exists community_identity_audit_created_idx on public.community_identity_audit(created_at desc);

-- Helpers used throughout RLS below.
create or replace function public.is_community_member(uid uuid default auth.uid()) returns boolean
language sql stable security definer set search_path=public as $$
  select exists(select 1 from public.member_access where user_id=uid and status='active');
$$;
create or replace function public.is_verified_community_member(uid uuid default auth.uid()) returns boolean
language sql stable security definer set search_path=public as $$
  select exists(select 1 from public.member_access where user_id=uid and status='active' and identity_status='verified');
$$;
create or replace function public.is_tcc_department_head(uid uuid default auth.uid(), dept uuid default null) returns boolean
language sql stable security definer set search_path=public as $$
  select exists(select 1 from public.user_roles where user_id=uid and role='department_head' and (dept is null or department_id=dept));
$$;
revoke all on function public.is_community_member(uuid) from public;
grant execute on function public.is_community_member(uuid) to authenticated;
revoke all on function public.is_verified_community_member(uuid) from public;
grant execute on function public.is_verified_community_member(uuid) to authenticated;
revoke all on function public.is_tcc_department_head(uuid,uuid) from public;
grant execute on function public.is_tcc_department_head(uuid,uuid) to authenticated;

alter table public.member_profiles enable row level security;
alter table public.member_access enable row level security;
alter table public.community_identity_audit enable row level security;

drop policy if exists "community active profiles read" on public.member_profiles;
create policy "community active profiles read" on public.member_profiles for select to authenticated
using (public.is_community_member(user_id) and public.is_community_member(auth.uid()));
drop policy if exists "community own profile insert" on public.member_profiles;
create policy "community own profile insert" on public.member_profiles for insert to authenticated
with check (user_id=auth.uid() and public.is_community_member(auth.uid()));
drop policy if exists "community own profile update" on public.member_profiles;
create policy "community own profile update" on public.member_profiles for update to authenticated
using (user_id=auth.uid() and exists(select 1 from public.member_access ma where ma.user_id=auth.uid() and ma.status='active' and ma.identity_status='verified'))
with check (user_id=auth.uid() and exists(select 1 from public.member_access ma where ma.user_id=auth.uid() and ma.status='active' and ma.identity_status='verified'));

-- Access itself is entirely server-managed (service role, after role checks).
-- Members may only read their own row from the client.
drop policy if exists "community member access self read" on public.member_access;
create policy "community member access self read" on public.member_access
for select to authenticated using (user_id = auth.uid());

drop policy if exists "identity audit admin read" on public.community_identity_audit;
create policy "identity audit admin read" on public.community_identity_audit for select to authenticated using (
  public.is_tcc_admin()
  or exists(select 1 from public.user_roles ur where ur.user_id=auth.uid() and ur.role='department_head' and ur.department_id=community_identity_audit.department_id)
);

-- ---------------------------------------------------------------------------
-- Community application (public, no login required — reviewed by admins/heads)
-- ---------------------------------------------------------------------------
create table if not exists public.community_applications(
  id uuid primary key default gen_random_uuid(),
  full_name text not null,
  email text not null,
  phone text,
  department_id uuid not null references public.departments(id) on delete restrict,
  username text,
  bio text,
  reason text,
  status text not null default 'pending' check(status in ('pending','approved','rejected','withdrawn')),
  reviewed_by uuid references auth.users(id) on delete set null,
  reviewed_at timestamptz,
  review_note text,
  provisioned_user_id uuid references auth.users(id) on delete set null,
  created_at timestamptz not null default now(),
  updated_at timestamptz not null default now()
);
create index if not exists community_applications_status_created_idx on public.community_applications(status,created_at desc);
create index if not exists community_applications_department_status_idx on public.community_applications(department_id,status);
create unique index if not exists community_applications_pending_email_idx on public.community_applications(lower(email)) where status in ('pending','approved');
alter table public.community_applications enable row level security;
-- Intentionally no client policies — the public application endpoint and admin review both use the service role.

-- ---------------------------------------------------------------------------
-- Privacy controls
-- ---------------------------------------------------------------------------
create table if not exists public.community_privacy(
  user_id uuid primary key references auth.users(id) on delete cascade,
  discoverable boolean not null default true,
  allow_connections boolean not null default true,
  allow_messages boolean not null default true,
  show_online boolean not null default true,
  created_at timestamptz not null default now(),
  updated_at timestamptz not null default now()
);
create index if not exists community_privacy_discoverable_idx on public.community_privacy(discoverable,allow_connections,allow_messages);
alter table public.community_privacy enable row level security;

drop policy if exists "community privacy own read" on public.community_privacy;
create policy "community privacy own read" on public.community_privacy
for select to authenticated using (user_id=auth.uid() and public.is_community_member(auth.uid()));
drop policy if exists "community privacy own insert" on public.community_privacy;
create policy "community privacy own insert" on public.community_privacy
for insert to authenticated with check (user_id=auth.uid() and public.is_community_member(auth.uid()));
drop policy if exists "community privacy own update" on public.community_privacy;
create policy "community privacy own update" on public.community_privacy
for update to authenticated using (user_id=auth.uid() and public.is_community_member(auth.uid()))
with check (user_id=auth.uid() and public.is_community_member(auth.uid()));

-- ---------------------------------------------------------------------------
-- Member connections (send/accept/decline; gates private chat)
-- ---------------------------------------------------------------------------
create table if not exists public.community_connections (
  requester_id uuid not null references auth.users(id) on delete cascade,
  addressee_id uuid not null references auth.users(id) on delete cascade,
  status text not null default 'pending' check (status in ('pending','accepted','declined','blocked')),
  created_at timestamptz not null default now(),
  updated_at timestamptz not null default now(),
  primary key (requester_id, addressee_id),
  check (requester_id <> addressee_id)
);
create index if not exists community_connections_addressee_idx on public.community_connections(addressee_id, status);
create index if not exists community_connections_requester_idx on public.community_connections(requester_id, status);
alter table public.community_connections enable row level security;

drop policy if exists "connections own read" on public.community_connections;
create policy "connections own read" on public.community_connections for select to authenticated
using (requester_id=auth.uid() or addressee_id=auth.uid());
-- Writes are server-only (service role) — prevents crafted client requests from bypassing connection rules.

-- ---------------------------------------------------------------------------
-- Private 1:1 chat
-- ---------------------------------------------------------------------------
create table if not exists public.conversations(
  id uuid primary key default gen_random_uuid(),
  kind text not null default 'direct' check(kind='direct'),
  created_at timestamptz not null default now()
);
create table if not exists public.conversation_members(
  conversation_id uuid not null references public.conversations(id) on delete cascade,
  user_id uuid not null references auth.users(id) on delete cascade,
  joined_at timestamptz not null default now(),
  primary key(conversation_id,user_id)
);
create table if not exists public.messages(
  id uuid primary key default gen_random_uuid(),
  conversation_id uuid not null references public.conversations(id) on delete cascade,
  sender_id uuid not null references auth.users(id) on delete cascade,
  body text not null check(length(trim(body)) between 1 and 4000),
  reply_to_id uuid references public.messages(id) on delete set null,
  attachment_url text,
  attachment_name text,
  attachment_type text,
  created_at timestamptz not null default now(),
  read_at timestamptz
);
create index if not exists conversation_members_user_idx on public.conversation_members(user_id);
create index if not exists messages_conversation_created_idx on public.messages(conversation_id,created_at);
create index if not exists messages_reply_idx on public.messages(reply_to_id);

create table if not exists public.message_reactions(
  message_id uuid not null references public.messages(id) on delete cascade,
  user_id uuid not null references auth.users(id) on delete cascade,
  emoji text not null check(length(emoji) between 1 and 16),
  created_at timestamptz not null default now(),
  primary key(message_id,user_id)
);
create index if not exists message_reactions_message_idx on public.message_reactions(message_id);

create table if not exists public.message_reads(
  message_id uuid not null references public.messages(id) on delete cascade,
  user_id uuid not null references auth.users(id) on delete cascade,
  read_at timestamptz not null default now(),
  primary key(message_id,user_id)
);
create index if not exists message_reads_user_idx on public.message_reads(user_id,read_at desc);

create table if not exists public.blocks(
  blocker_id uuid not null references auth.users(id) on delete cascade,
  blocked_id uuid not null references auth.users(id) on delete cascade,
  created_at timestamptz not null default now(),
  primary key(blocker_id,blocked_id),
  check(blocker_id <> blocked_id)
);

create table if not exists public.community_reports(
  id uuid primary key default gen_random_uuid(),
  reporter_id uuid not null references auth.users(id) on delete cascade,
  reported_id uuid references auth.users(id) on delete set null,
  conversation_id uuid references public.conversations(id) on delete set null,
  message_id uuid references public.messages(id) on delete set null,
  reason text not null check(length(trim(reason)) between 3 and 1000),
  status text not null default 'open' check(status in ('open','reviewed','closed')),
  created_at timestamptz not null default now()
);

alter table public.conversations enable row level security;
alter table public.conversation_members enable row level security;
alter table public.messages enable row level security;
alter table public.message_reactions enable row level security;
alter table public.message_reads enable row level security;
alter table public.blocks enable row level security;
alter table public.community_reports enable row level security;

drop policy if exists "community conversation members read" on public.conversation_members;
create policy "community conversation members read" on public.conversation_members for select to authenticated
using (user_id=auth.uid() and public.is_community_member(auth.uid()));
drop policy if exists "community conversation members insert" on public.conversation_members;
create policy "community conversation members insert" on public.conversation_members for insert to authenticated
with check (user_id=auth.uid() and public.is_community_member(auth.uid()));

drop policy if exists "community messages read" on public.messages;
create policy "community messages read" on public.messages for select to authenticated
using (sender_id=auth.uid() or exists(select 1 from public.conversation_members cm where cm.conversation_id=messages.conversation_id and cm.user_id=auth.uid()));
drop policy if exists "community messages insert" on public.messages;
create policy "community messages insert" on public.messages for insert to authenticated
with check (sender_id=auth.uid() and public.is_community_member(auth.uid()) and exists(select 1 from public.conversation_members cm where cm.conversation_id=messages.conversation_id and cm.user_id=auth.uid()));
drop policy if exists "community messages update" on public.messages;
create policy "community messages update" on public.messages for update to authenticated
using (sender_id=auth.uid()) with check (sender_id=auth.uid());

drop policy if exists "message reactions read" on public.message_reactions;
create policy "message reactions read" on public.message_reactions for select to authenticated using (
  exists (select 1 from public.messages m join public.conversation_members cm on cm.conversation_id=m.conversation_id where m.id=message_reactions.message_id and cm.user_id=auth.uid() and public.is_community_member(auth.uid()))
);
drop policy if exists "message reactions own write" on public.message_reactions;
create policy "message reactions own write" on public.message_reactions for all to authenticated
using (user_id=auth.uid() and public.is_community_member(auth.uid())) with check (user_id=auth.uid() and public.is_community_member(auth.uid()));

drop policy if exists "community message reads own" on public.message_reads;
create policy "community message reads own" on public.message_reads for all to authenticated
using(user_id=auth.uid() and public.is_community_member(auth.uid()))
with check(user_id=auth.uid() and public.is_community_member(auth.uid()));

drop policy if exists "community blocks own" on public.blocks;
create policy "community blocks own" on public.blocks for all to authenticated
using (blocker_id=auth.uid()) with check (blocker_id=auth.uid() and public.is_community_member(auth.uid()));
drop policy if exists "community reports own" on public.community_reports;
create policy "community reports own" on public.community_reports for insert to authenticated
with check (reporter_id=auth.uid() and public.is_community_member(auth.uid()));

-- Private bucket for chat file attachments — uploads performed server-side by the API.
insert into storage.buckets(id,name,public) values ('community-chat-media','community-chat-media',false) on conflict (id) do nothing;

-- Public bucket for avatars, with per-user folder scoping.
insert into storage.buckets (id, name, public) values ('community-avatars', 'community-avatars', true)
on conflict (id) do update set public = true;
drop policy if exists "community avatars public read" on storage.objects;
create policy "community avatars public read" on storage.objects for select using (bucket_id = 'community-avatars');
drop policy if exists "community avatars own insert" on storage.objects;
create policy "community avatars own insert" on storage.objects for insert to authenticated
with check (bucket_id = 'community-avatars' and (storage.foldername(name))[1] = auth.uid()::text and (storage.extension(name) in ('jpg','jpeg','png','webp','gif')));
drop policy if exists "community avatars own update" on storage.objects;
create policy "community avatars own update" on storage.objects for update to authenticated
using (bucket_id = 'community-avatars' and (storage.foldername(name))[1] = auth.uid()::text)
with check (bucket_id = 'community-avatars' and (storage.foldername(name))[1] = auth.uid()::text);
drop policy if exists "community avatars own delete" on storage.objects;
create policy "community avatars own delete" on storage.objects for delete to authenticated
using (bucket_id = 'community-avatars' and (storage.foldername(name))[1] = auth.uid()::text);

-- ---------------------------------------------------------------------------
-- Departmental group chats
-- ---------------------------------------------------------------------------
create table if not exists public.department_group_chats(
  id uuid primary key default gen_random_uuid(),
  department_id uuid not null unique references public.departments(id) on delete cascade,
  name text not null,
  created_at timestamptz not null default now(),
  created_by uuid references auth.users(id) on delete set null
);
create table if not exists public.department_group_members(
  group_id uuid not null references public.department_group_chats(id) on delete cascade,
  user_id uuid not null references auth.users(id) on delete cascade,
  joined_at timestamptz not null default now(),
  primary key(group_id,user_id)
);
create table if not exists public.department_group_messages(
  id uuid primary key default gen_random_uuid(),
  group_id uuid not null references public.department_group_chats(id) on delete cascade,
  sender_id uuid not null references auth.users(id) on delete cascade,
  body text not null check(length(trim(body)) between 1 and 4000),
  reply_to_id uuid references public.department_group_messages(id) on delete set null,
  attachment_url text,
  attachment_name text,
  attachment_type text,
  created_at timestamptz not null default now()
);
create table if not exists public.department_group_reactions(
  message_id uuid not null references public.department_group_messages(id) on delete cascade,
  user_id uuid not null references auth.users(id) on delete cascade,
  emoji text not null check(length(emoji) between 1 and 16),
  created_at timestamptz not null default now(),
  primary key(message_id,user_id)
);
create table if not exists public.department_group_reads(
  message_id uuid not null references public.department_group_messages(id) on delete cascade,
  user_id uuid not null references auth.users(id) on delete cascade,
  read_at timestamptz not null default now(),
  primary key(message_id,user_id)
);
create index if not exists dgm_user_idx on public.department_group_members(user_id);
create index if not exists dgm_group_idx on public.department_group_members(group_id);
create index if not exists dgm_messages_idx on public.department_group_messages(group_id,created_at);
create index if not exists group_reactions_message_idx on public.department_group_reactions(message_id);
create index if not exists group_messages_reply_idx on public.department_group_messages(reply_to_id);
create index if not exists department_group_reads_user_idx on public.department_group_reads(user_id,read_at desc);
create index if not exists user_roles_department_role_idx2 on public.user_roles(department_id) where role='department_head';

alter table public.department_group_chats enable row level security;
alter table public.department_group_members enable row level security;
alter table public.department_group_messages enable row level security;
alter table public.department_group_reactions enable row level security;
alter table public.department_group_reads enable row level security;

drop policy if exists "department group read" on public.department_group_chats;
create policy "department group read" on public.department_group_chats for select to authenticated
using (public.is_community_member(auth.uid()) and exists (select 1 from public.member_access ma where ma.user_id=auth.uid() and ma.status='active' and ma.department_id=department_group_chats.department_id));

drop policy if exists "department group members read" on public.department_group_members;
create policy "department group members read" on public.department_group_members for select to authenticated
using (user_id=auth.uid() and public.is_community_member(auth.uid()));

drop policy if exists "department group messages read" on public.department_group_messages;
create policy "department group messages read" on public.department_group_messages for select to authenticated
using (exists(select 1 from public.department_group_members gm where gm.group_id=department_group_messages.group_id and gm.user_id=auth.uid()) and public.is_community_member(auth.uid()));
drop policy if exists "department group messages insert" on public.department_group_messages;
create policy "department group messages insert" on public.department_group_messages for insert to authenticated
with check (sender_id=auth.uid() and public.is_community_member(auth.uid()) and exists(select 1 from public.department_group_members gm where gm.group_id=department_group_messages.group_id and gm.user_id=auth.uid()));

drop policy if exists "group reactions read" on public.department_group_reactions;
create policy "group reactions read" on public.department_group_reactions for select to authenticated using (
  exists (select 1 from public.department_group_messages m join public.department_group_members gm on gm.group_id=m.group_id where m.id=department_group_reactions.message_id and gm.user_id=auth.uid() and public.is_community_member(auth.uid()))
);
drop policy if exists "group reactions own write" on public.department_group_reactions;
create policy "group reactions own write" on public.department_group_reactions for all to authenticated
using (user_id=auth.uid() and public.is_community_member(auth.uid())) with check (user_id=auth.uid() and public.is_community_member(auth.uid()));

drop policy if exists "community group reads own" on public.department_group_reads;
create policy "community group reads own" on public.department_group_reads for all to authenticated
using(user_id=auth.uid() and public.is_community_member(auth.uid()))
with check(user_id=auth.uid() and public.is_community_member(auth.uid()));

-- ---------------------------------------------------------------------------
-- Notification center
-- ---------------------------------------------------------------------------
create table if not exists public.community_notifications (
  id uuid primary key default gen_random_uuid(),
  user_id uuid not null references auth.users(id) on delete cascade,
  actor_id uuid null references auth.users(id) on delete set null,
  kind text not null check (kind in (
    'message','direct_message','connection_request','connection_accepted',
    'group_message','event_reminder','event_update','announcement',
    'feed_comment','feed_like','admin','system','community_access_approved'
  )),
  title text not null check (char_length(trim(title)) between 1 and 160),
  body text,
  link text,
  metadata jsonb not null default '{}'::jsonb,
  read_at timestamptz null,
  created_at timestamptz not null default now()
);
create index if not exists community_notifications_user_created_idx on public.community_notifications(user_id, created_at desc);
create index if not exists community_notifications_unread_idx on public.community_notifications(user_id, read_at, created_at desc);
alter table public.community_notifications enable row level security;

drop policy if exists "notifications own select" on public.community_notifications;
create policy "notifications own select" on public.community_notifications for select to authenticated using (user_id = auth.uid());
drop policy if exists "notifications own update" on public.community_notifications;
create policy "notifications own update" on public.community_notifications for update to authenticated
using (user_id = auth.uid()) with check (user_id = auth.uid());
-- Notifications are created server-side (service role) only.

-- ---------------------------------------------------------------------------
-- Social feed
-- ---------------------------------------------------------------------------
create table if not exists public.community_posts (
  id uuid primary key default gen_random_uuid(),
  author_id uuid not null references auth.users(id) on delete cascade,
  department_id uuid null references public.departments(id) on delete set null,
  body text not null check (char_length(trim(body)) between 1 and 4000),
  created_at timestamptz not null default now(),
  updated_at timestamptz not null default now()
);
create index if not exists community_posts_created_idx on public.community_posts(created_at desc);
create index if not exists community_posts_department_idx on public.community_posts(department_id);

create table if not exists public.community_post_likes (
  post_id uuid not null references public.community_posts(id) on delete cascade,
  user_id uuid not null references auth.users(id) on delete cascade,
  created_at timestamptz not null default now(),
  primary key (post_id, user_id)
);
create table if not exists public.community_post_comments (
  id uuid primary key default gen_random_uuid(),
  post_id uuid not null references public.community_posts(id) on delete cascade,
  author_id uuid not null references auth.users(id) on delete cascade,
  body text not null check (char_length(trim(body)) between 1 and 1000),
  created_at timestamptz not null default now()
);
create index if not exists community_post_comments_idx on public.community_post_comments(post_id, created_at);

alter table public.community_posts enable row level security;
alter table public.community_post_likes enable row level security;
alter table public.community_post_comments enable row level security;

drop policy if exists "community posts select active members" on public.community_posts;
create policy "community posts select active members" on public.community_posts for select to authenticated using (
  exists (select 1 from public.member_access ma where ma.user_id = auth.uid() and ma.status = 'active')
  and (department_id is null or department_id = (select ma.department_id from public.member_access ma where ma.user_id = auth.uid() and ma.status = 'active'))
);
drop policy if exists "community posts insert active members" on public.community_posts;
create policy "community posts insert active members" on public.community_posts for insert to authenticated with check (
  author_id = auth.uid()
  and exists (select 1 from public.member_access ma where ma.user_id = auth.uid() and ma.status = 'active')
  and (department_id is null or department_id = (select ma.department_id from public.member_access ma where ma.user_id = auth.uid() and ma.status = 'active'))
);
drop policy if exists "community posts update own" on public.community_posts;
create policy "community posts update own" on public.community_posts for update to authenticated using (author_id = auth.uid()) with check (author_id = auth.uid());
drop policy if exists "community posts delete own" on public.community_posts;
create policy "community posts delete own" on public.community_posts for delete to authenticated using (author_id = auth.uid());

drop policy if exists "community post likes active" on public.community_post_likes;
create policy "community post likes active" on public.community_post_likes for all to authenticated
using (exists (select 1 from public.member_access ma where ma.user_id = auth.uid() and ma.status = 'active'))
with check (user_id = auth.uid() and exists (select 1 from public.member_access ma where ma.user_id = auth.uid() and ma.status = 'active'));

drop policy if exists "community comments active" on public.community_post_comments;
create policy "community comments active" on public.community_post_comments for all to authenticated
using (exists (select 1 from public.member_access ma where ma.user_id = auth.uid() and ma.status = 'active'))
with check (author_id = auth.uid() and exists (select 1 from public.member_access ma where ma.user_id = auth.uid() and ma.status = 'active'));

-- ---------------------------------------------------------------------------
-- Official groups, events, RSVPs, announcements
-- ---------------------------------------------------------------------------
create table if not exists public.community_groups (id uuid primary key default gen_random_uuid(), name text not null check(char_length(trim(name)) between 2 and 120), description text, department_id uuid references public.departments(id) on delete set null, is_official boolean not null default true, created_by uuid not null references auth.users(id) on delete restrict, created_at timestamptz not null default now(), updated_at timestamptz not null default now());
create table if not exists public.community_group_members (group_id uuid references public.community_groups(id) on delete cascade, user_id uuid references auth.users(id) on delete cascade, joined_at timestamptz not null default now(), primary key(group_id,user_id));
create table if not exists public.community_events (
  id uuid primary key default gen_random_uuid(), title text not null check(char_length(trim(title)) between 2 and 160), description text,
  starts_at timestamptz not null, ends_at timestamptz, location text, department_id uuid references public.departments(id) on delete set null,
  published boolean not null default true, cancelled boolean not null default false,
  max_attendees integer null check (max_attendees is null or max_attendees > 0),
  created_by uuid not null references auth.users(id) on delete restrict, created_at timestamptz not null default now(), updated_at timestamptz not null default now()
);
create table if not exists public.community_event_rsvps (event_id uuid references public.community_events(id) on delete cascade, user_id uuid references auth.users(id) on delete cascade, status text not null default 'going' check (status in ('going','interested','not_going')), created_at timestamptz not null default now(), updated_at timestamptz not null default now(), primary key(event_id,user_id));
create table if not exists public.community_announcements (id uuid primary key default gen_random_uuid(), title text not null check(char_length(trim(title)) between 2 and 160), body text not null check(char_length(trim(body)) between 1 and 5000), department_id uuid references public.departments(id) on delete set null, created_by uuid not null references auth.users(id) on delete restrict, published boolean not null default true, created_at timestamptz not null default now(), updated_at timestamptz not null default now());

create index if not exists community_events_starts_idx on public.community_events(starts_at);
create index if not exists community_events_published_idx on public.community_events(published, cancelled, starts_at);
create index if not exists community_announcements_created_idx on public.community_announcements(created_at desc);

create table if not exists public.community_content_audit (
  id uuid primary key default gen_random_uuid(),
  actor_id uuid not null references auth.users(id) on delete restrict,
  department_id uuid null references public.departments(id) on delete set null,
  content_type text not null check (content_type in ('event','announcement')),
  content_id uuid not null,
  action text not null check (action in ('create','update','publish','unpublish','cancel','delete')),
  details jsonb,
  created_at timestamptz not null default now()
);
create index if not exists community_content_audit_idx on public.community_content_audit(created_at desc);

alter table public.community_groups enable row level security;
alter table public.community_group_members enable row level security;
alter table public.community_events enable row level security;
alter table public.community_event_rsvps enable row level security;
alter table public.community_announcements enable row level security;
alter table public.community_content_audit enable row level security;

drop policy if exists "groups active members read" on public.community_groups;
create policy "groups active members read" on public.community_groups for select to authenticated using(exists(select 1 from public.member_access ma where ma.user_id=auth.uid() and ma.status='active') and (department_id is null or department_id=(select ma.department_id from public.member_access ma where ma.user_id=auth.uid() and ma.status='active')));
drop policy if exists "group members self" on public.community_group_members;
create policy "group members self" on public.community_group_members for all to authenticated using(user_id=auth.uid()) with check(user_id=auth.uid() and exists(select 1 from public.member_access ma where ma.user_id=auth.uid() and ma.status='active'));
drop policy if exists "events active members read" on public.community_events;
create policy "events active members read" on public.community_events for select to authenticated using(exists(select 1 from public.member_access ma where ma.user_id=auth.uid() and ma.status='active') and (department_id is null or department_id=(select ma.department_id from public.member_access ma where ma.user_id=auth.uid() and ma.status='active')));
drop policy if exists "rsvps self" on public.community_event_rsvps;
create policy "rsvps self" on public.community_event_rsvps for all to authenticated using(user_id=auth.uid()) with check(user_id=auth.uid() and exists(select 1 from public.member_access ma where ma.user_id=auth.uid() and ma.status='active'));
drop policy if exists "announcements active members read" on public.community_announcements;
create policy "announcements active members read" on public.community_announcements for select to authenticated using(published=true and exists(select 1 from public.member_access ma where ma.user_id=auth.uid() and ma.status='active') and (department_id is null or department_id=(select ma.department_id from public.member_access ma where ma.user_id=auth.uid() and ma.status='active')));
-- community_content_audit has no client policies — admin API writes it with the service role.

-- ---------------------------------------------------------------------------
-- Realtime
-- ---------------------------------------------------------------------------
do $$ begin alter publication supabase_realtime add table public.messages; exception when duplicate_object then null; end $$;
do $$ begin alter publication supabase_realtime add table public.department_group_messages; exception when duplicate_object then null; end $$;
do $$ begin alter publication supabase_realtime add table public.community_notifications; exception when duplicate_object then null; end $$;
do $$ begin alter publication supabase_realtime add table public.community_connections; exception when duplicate_object then null; end $$;
do $$ begin alter publication supabase_realtime add table public.community_posts; exception when duplicate_object then null; end $$;
do $$ begin alter publication supabase_realtime add table public.community_post_likes; exception when duplicate_object then null; end $$;
do $$ begin alter publication supabase_realtime add table public.community_post_comments; exception when duplicate_object then null; end $$;
do $$ begin alter publication supabase_realtime add table public.community_events; exception when duplicate_object then null; end $$;
do $$ begin alter publication supabase_realtime add table public.community_announcements; exception when duplicate_object then null; end $$;
