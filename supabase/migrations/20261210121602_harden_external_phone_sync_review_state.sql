-- Defense in depth: external feed content must never approve its own records.
-- Existing review decisions and administrator deactivations are preserved on conflict.
create or replace function public.upsert_external_phone_records(p_rows jsonb)
returns integer
language plpgsql
security definer
set search_path = ''
as $function$
declare
  v_count integer := 0;
begin
  if p_rows is null or jsonb_typeof(p_rows) <> 'array' then
    raise exception 'p_rows_must_be_array';
  end if;
  if jsonb_array_length(p_rows) > 5000 then
    raise exception 'too_many_rows';
  end if;

  insert into public.external_phone_records (
    source_id, source_name, phone_number, normalized_number, category,
    description, company_name, source_record_url, source_published_at,
    source_hash, review_status, is_active, last_seen_at, updated_at
  )
  select
    x.source_id, x.source_name, x.phone_number, x.normalized_number,
    coalesce(nullif(x.category, ''), 'その他'),
    nullif(x.description, ''), nullif(x.company_name, ''),
    nullif(x.source_record_url, ''), x.source_published_at,
    x.source_hash, 'pending', true, now(), now()
  from jsonb_to_recordset(p_rows) as x(
    source_id uuid,
    source_name text,
    phone_number text,
    normalized_number text,
    category text,
    description text,
    company_name text,
    source_record_url text,
    source_published_at timestamptz,
    source_hash text,
    review_status text
  )
  on conflict (source_id, source_hash) do update
  set source_name = excluded.source_name,
      phone_number = excluded.phone_number,
      normalized_number = excluded.normalized_number,
      category = excluded.category,
      description = excluded.description,
      company_name = excluded.company_name,
      source_record_url = excluded.source_record_url,
      source_published_at = coalesce(excluded.source_published_at, public.external_phone_records.source_published_at),
      last_seen_at = now(),
      updated_at = now();

  get diagnostics v_count = row_count;
  return v_count;
end;
$function$;

revoke all on function public.upsert_external_phone_records(jsonb) from public, anon, authenticated;
grant execute on function public.upsert_external_phone_records(jsonb) to service_role;
