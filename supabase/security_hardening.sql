-- TCC Security Hardening
-- Run after schema.sql and tcc_v8_safe_migration.sql.

-- ---------------------------------------------------------------------------
-- 1. Close the direct-insert bypass on public-facing tables.
--
-- schema.sql's original policies let ANY holder of the public anon key
-- (which is always embedded in every page's client-side JS — that's normal
-- and expected for Supabase) insert directly into these tables via the
-- Supabase REST API, with no validation at all. The app itself never uses
-- this path: /api/forms.js (contact, subscribe, prayer-requests) writes
-- through the service-role key (which bypasses RLS regardless), so these
-- anon-insert policies serve no purpose for the app but do let anyone script
-- mass spam/garbage submissions straight past the API's validation, honeypot
-- fields and rate limiting.
drop policy if exists "public insert subscribers" on public.subscribers;
drop policy if exists "public insert prayer" on public.prayer_requests;
drop policy if exists "public insert visitors" on public.visitors;

-- ---------------------------------------------------------------------------
-- 2. Lightweight abuse throttling for public POST endpoints.
--
-- Vercel serverless functions are stateless between invocations, so an
-- in-memory counter doesn't work for rate limiting. This table gives
-- api/forms.js a shared place to record and check submission counts per IP,
-- without needing an external service like Redis.
create table if not exists public.rate_limit_log (
  id bigint generated always as identity primary key,
  bucket text not null,
  ip_hash text not null,
  created_at timestamptz not null default now()
);
create index if not exists rate_limit_log_lookup_idx
  on public.rate_limit_log(bucket, ip_hash, created_at desc);

alter table public.rate_limit_log enable row level security;
-- No policies added — only the service-role API (api/_ratelimit.js) reads/writes this table.
