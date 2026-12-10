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
