-- Call Guard Google Play Billing private schema preparation.
-- Reference record of SQL applied to Supabase project fqrcycsthmnwhvkmzowy.
-- This is not a CLI-generated migration file. Do not replay blindly on production.

create table if not exists private.play_subscription_entitlements (
  user_id uuid primary key references auth.users(id) on delete cascade,
  product_id text not null,
  purchase_token_hash text not null unique
    check (purchase_token_hash ~ '^[0-9a-f]{64}$'),
  subscription_state text not null
    check (subscription_state in (
      'ACTIVE', 'CANCELED', 'IN_GRACE_PERIOD',
      'ON_HOLD', 'PAUSED', 'EXPIRED', 'REVOKED', 'PENDING', 'UNKNOWN'
    )),
  expiry_time timestamptz,
  auto_renew_enabled boolean,
  updated_at timestamptz not null default now()
);

create index if not exists play_subscription_entitlements_expiry_idx
  on private.play_subscription_entitlements (expiry_time);

create table if not exists private.play_rtdn_events (
  message_id text primary key,
  received_at timestamptz not null default now(),
  processed_at timestamptz,
  processing_result text,
  status text not null default 'received'
    check (status in ('received', 'processed', 'failed'))
);

alter table private.play_subscription_entitlements enable row level security;
alter table private.play_rtdn_events enable row level security;

revoke all on table private.play_subscription_entitlements from public, anon, authenticated;
revoke all on table private.play_rtdn_events from public, anon, authenticated;
grant usage on schema private to service_role;
grant select, insert, update, delete on table private.play_subscription_entitlements to service_role;
grant select, insert, update, delete on table private.play_rtdn_events to service_role;

-- Verified after applying:
-- RLS enabled on both tables.
-- anon SELECT: false
-- authenticated SELECT: false
-- service_role SELECT: true

-- Service-role-only RPC wrappers. SECURITY INVOKER is intentional:
-- the caller must have the service_role table privileges; no SECURITY DEFINER bypass.
create or replace function public.upsert_play_subscription_entitlement(
  p_user_id uuid,
  p_product_id text,
  p_purchase_token_hash text,
  p_subscription_state text,
  p_expiry_time timestamptz,
  p_auto_renew_enabled boolean
)
returns void
language sql
security invoker
set search_path = ''
as $$
  insert into private.play_subscription_entitlements (
    user_id, product_id, purchase_token_hash, subscription_state,
    expiry_time, auto_renew_enabled, updated_at
  )
  values (
    p_user_id, p_product_id, p_purchase_token_hash, p_subscription_state,
    p_expiry_time, p_auto_renew_enabled, now()
  )
  on conflict (user_id) do update set
    product_id = excluded.product_id,
    purchase_token_hash = excluded.purchase_token_hash,
    subscription_state = excluded.subscription_state,
    expiry_time = excluded.expiry_time,
    auto_renew_enabled = excluded.auto_renew_enabled,
    updated_at = now();
$$;

create or replace function public.get_play_subscription_entitlement(p_user_id uuid)
returns table (
  product_id text,
  subscription_state text,
  expiry_time timestamptz,
  auto_renew_enabled boolean,
  updated_at timestamptz
)
language sql
security invoker
set search_path = ''
as $$
  select e.product_id, e.subscription_state, e.expiry_time,
         e.auto_renew_enabled, e.updated_at
  from private.play_subscription_entitlements as e
  where e.user_id = p_user_id;
$$;

create or replace function public.claim_play_rtdn_event(p_message_id text)
returns boolean
language plpgsql
security invoker
set search_path = ''
as $$
begin
  insert into private.play_rtdn_events (message_id)
  values (p_message_id)
  on conflict (message_id) do nothing;
  return found;
end;
$$;

create or replace function public.set_play_rtdn_event_result(
  p_message_id text,
  p_status text,
  p_processing_result text
)
returns void
language sql
security invoker
set search_path = ''
as $$
  update private.play_rtdn_events
  set status = p_status,
      processing_result = p_processing_result,
      processed_at = case when p_status = 'processed' then now() else null end
  where message_id = p_message_id;
$$;

revoke all on function public.upsert_play_subscription_entitlement(uuid, text, text, text, timestamptz, boolean) from public, anon, authenticated;
revoke all on function public.get_play_subscription_entitlement(uuid) from public, anon, authenticated;
revoke all on function public.claim_play_rtdn_event(text) from public, anon, authenticated;
revoke all on function public.set_play_rtdn_event_result(text, text, text) from public, anon, authenticated;

grant execute on function public.upsert_play_subscription_entitlement(uuid, text, text, text, timestamptz, boolean) to service_role;
grant execute on function public.get_play_subscription_entitlement(uuid) to service_role;
grant execute on function public.claim_play_rtdn_event(text) to service_role;
grant execute on function public.set_play_rtdn_event_result(text, text, text) to service_role;

-- RTDN event claim uses three outcomes: claimed / processed / busy.
-- A failed or stale received event can be retried; processed events are idempotently ignored.
drop function if exists public.claim_play_rtdn_event(text);
create function public.claim_play_rtdn_event(p_message_id text)
returns text
language plpgsql
security invoker
set search_path = ''
as $$
begin
  insert into private.play_rtdn_events (message_id, status)
  values (p_message_id, 'received')
  on conflict (message_id) do nothing;
  if found then return 'claimed'; end if;

  update private.play_rtdn_events
  set status = 'received', received_at = now(),
      processed_at = null, processing_result = null
  where message_id = p_message_id
    and (status = 'failed' or (status = 'received' and received_at < now() - interval '5 minutes'));
  if found then return 'claimed'; end if;

  if exists (select 1 from private.play_rtdn_events where message_id = p_message_id and status = 'processed') then
    return 'processed';
  end if;
  return 'busy';
end;
$$;

create or replace function public.get_play_subscription_by_token_hash(p_purchase_token_hash text)
returns table (user_id uuid, product_id text, subscription_state text, expiry_time timestamptz)
language sql
security invoker
set search_path = ''
as $$
  select e.user_id, e.product_id, e.subscription_state, e.expiry_time
  from private.play_subscription_entitlements as e
  where e.purchase_token_hash = p_purchase_token_hash;
$$;

revoke all on function public.claim_play_rtdn_event(text) from public, anon, authenticated;
revoke all on function public.get_play_subscription_by_token_hash(text) from public, anon, authenticated;
grant execute on function public.claim_play_rtdn_event(text) to service_role;
grant execute on function public.get_play_subscription_by_token_hash(text) to service_role;
