create index if not exists published_reports_normalized_phone_idx
on public.published_reports (
  (regexp_replace(phone_number, '[^0-9]', '', 'g')),
  created_at desc
);
