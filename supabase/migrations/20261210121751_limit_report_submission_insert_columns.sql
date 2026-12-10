-- Restrict public report submissions to fields used by the submission form.
-- IDs, timestamps, reviewer fields, and publication metadata remain server-controlled.
revoke insert on table public.reports from anon, authenticated;
grant insert (name, phone_number, category, description, status, user_id)
on table public.reports to anon, authenticated;
