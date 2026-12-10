create or replace function public.lookup_published_phone_reports(p_phone text)
returns table (
  phone_number text,
  category text,
  description text,
  company_name text,
  created_at timestamptz
)
language plpgsql
stable
security invoker
set search_path = pg_catalog, public
as $function$
declare
  v_digits text;
  v_variants text[];
begin
  v_digits := regexp_replace(coalesce(p_phone, ''), '[^0-9]', '', 'g');

  if left(v_digits, 4) = '0081' and length(v_digits) >= 11 then
    v_digits := '0' || substr(v_digits, 5);
  elsif left(v_digits, 2) = '81' and length(v_digits) >= 11 then
    v_digits := '0' || substr(v_digits, 3);
  end if;

  if length(v_digits) < 7 or length(v_digits) > 20 then
    return;
  end if;

  v_variants := array[
    v_digits,
    case when left(v_digits, 1) = '0' then '81' || substr(v_digits, 2) else v_digits end,
    '81' || v_digits,
    case when left(v_digits, 1) = '0' then '0081' || substr(v_digits, 2) else v_digits end,
    '0081' || v_digits
  ];

  return query
    select pr.phone_number, pr.category, pr.description, pr.company_name, pr.created_at
    from public.published_reports pr
    where regexp_replace(pr.phone_number, '[^0-9]', '', 'g') = any(v_variants)
    order by pr.created_at desc
    limit 5;
end;
$function$;

revoke all on function public.lookup_published_phone_reports(text) from public;
grant execute on function public.lookup_published_phone_reports(text) to anon, authenticated;
