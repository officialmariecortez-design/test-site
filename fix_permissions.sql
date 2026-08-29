-- =========================================================
-- Atlas Tracking — grant fix
-- RLS policies alone don't grant table access; Postgres needs
-- an explicit GRANT before RLS is even evaluated. This is why
-- is_admin() succeeds but the query still fails.
-- Safe to run any number of times.
-- =========================================================

grant select, update on public.shipments to authenticated;
grant select, insert on public.tracking_events to authenticated;
grant select on public.profiles to authenticated;
