# The Christocentric Church — v8

Clean Vercel + Supabase deployment package.

## Supabase
Run these in the Supabase SQL Editor, **in this order**:
1. `supabase/schema.sql` — creates the base tables (`sermons`, `events`,
   `announcements`, `prayer_requests`, `visitors`, `subscribers`,
   `giving_records`, `church_settings`, `gallery_photos`, `departments`).
   **Required** — skipping this leaves the database without the tables the
   Contact form, Prayer Requests, Events, Sermons, Announcements, and Giving
   admin panels all depend on.
2. `supabase/tcc_v8_safe_migration.sql` — adds the Hero/About fields to
   `church_settings`, and creates `news`, `prophetic_words`, `live_status`.
   Also required — `content.js` and `live-status.js` query these.
3. `supabase/fix_permissions.sql` — run once, any time after step 1, if you
   ever see "permission denied for table ..." errors from the admin
   dashboard. Grants the Postgres-level privileges RLS policies alone don't
   cover for the service-role key.
4. `supabase/security_hardening.sql` — closes a gap where the public anon
   key could insert directly into `subscribers`/`prayer_requests`/`visitors`
   via the Supabase REST API, bypassing all of `api/forms.js`'s validation.
   Also adds the `rate_limit_log` table used by `api/_ratelimit.js`.
5. `supabase/community_platform.sql` — **optional.** Only run this if you
   want the Community/social platform (member directory, private chat,
   department group chats, connections, social feed, groups/events,
   notifications, department heads). Skip it entirely if you only want the
   public church website + admin CMS from steps 1-4. It's a single
   consolidated file, safe to run standalone any time after step 1.

Every file is written with `if not exists` / idempotent guards, so re-running
the whole list on a database that already has some of it applied is safe.

## Community platform (optional)
If you ran `supabase/community_platform.sql`, you also get:
- `community.html` — the member-facing app: discover members, connections,
  private chat, departmental group chat, social feed, groups/events,
  notifications, profile/privacy settings.
- `community-apply.html` — a public application form. **Not linked from the
  public site's navigation on purpose** — access is admin/department-head
  controlled, not open self-signup. Share the URL directly with people you
  want to invite to apply.
- `department-head.html` — lets a department head grant/manage access for
  their own department only, without full admin rights.
- Admin dashboard → **Community** section: grant/verify/suspend member
  access, review applications, assign department heads, moderate chat
  reports, and view the identity/verification audit trail.

Community access is entirely separate from site-admin access
(`ADMIN_EMAILS`). Granting someone Community access does not make them a
site admin, and vice versa. Nobody gets into `community.html` without an
admin or department head explicitly granting them access first — there is
no open signup path.

## Project structure
- `index.html` — public website
- `admin/index.html` — admin dashboard
- `api/*.js` — Vercel serverless API functions (9 functions total — Hobby
  plan's limit is 12; see "API route consolidation" below for how the
  count stays low even with the Community platform included)
- `supabase/schema.sql` — base database tables (required first)
- `supabase/tcc_v8_safe_migration.sql` — additional database columns/tables
- `supabase/community_platform.sql` — optional Community/social platform

## API route consolidation
`api/content.js` (GET reads: news, events, departments, photos, live-status,
etc.), `api/forms.js` (POST: contact, subscribe, prayer-requests), and
`api/system.js` (config, health, auth-status) are each single dispatcher
files routing on a `?type=` query param, with `vercel.json` rewriting the
old familiar URLs (`/api/contact`, `/api/news`, `/api/config`, ...) to them
transparently. `api/community.js` is one large file covering the entire
Community platform (messages, connections, groups, events, notifications,
department-head/admin actions) via an `?action=` dispatch, the same pattern.
This keeps the deployment at 9 functions total, comfortably under the Hobby
plan's 12-function cap, with room for roughly 3 more before you'd need to
consolidate further or upgrade to Pro.

## Vercel
Import the GitHub repository with the files at repository root.
Use:
- Framework Preset: Other
- Root Directory: `.`
- Build Command: empty
- Output Directory: empty
- Install Command: `npm install`

`vercel.json` in this repo defines the URL rewrites and security headers —
it is required, not optional, for the API consolidation above to work.

## Environment variables
Set these in Vercel:
- SUPABASE_URL
- SUPABASE_ANON_KEY (or SUPABASE_PUBLISHABLE_KEY)
- SUPABASE_SERVICE_ROLE_KEY
- ADMIN_EMAILS

`ADMIN_EMAILS` must contain the exact Supabase Auth email allowed to use `/admin/`.

