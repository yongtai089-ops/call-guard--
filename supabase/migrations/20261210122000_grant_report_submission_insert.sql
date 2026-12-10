-- Allow report submissions through the public API.
-- The reports_public_submit_pending RLS policy still enforces pending-only,
-- bounded fields, valid phone length, and authenticated user ownership.
grant insert on table public.reports to anon, authenticated;
