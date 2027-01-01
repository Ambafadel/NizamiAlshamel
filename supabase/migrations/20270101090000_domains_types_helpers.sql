-- ═══════════════════════════════════════════════════════════════════════════
--  0001 · الأنواع والمساعدات المشتركة — Domains, enum types, helpers
--  المراجعة: البند #4 (أعداد عشرية دقيقة للمال والأوزان)
--            البند #12 (المنطقة الزمنية ليوم العمل)
--  Depends on: nothing. Run first.
-- ═══════════════════════════════════════════════════════════════════════════

-- ── Domains: the single place where precision is defined (review #4) ───────
-- Money and mass are NEVER float. numeric(18,2) for currency,
-- numeric(18,3) for kilograms so the smallest unit is 1 gram.
create domain money_amount as numeric(18,2);
create domain kg_qty       as numeric(18,3) check (value >= 0);  -- unsigned weight
create domain kg_delta     as numeric(18,3);                     -- signed weight
create domain fx_rate      as numeric(18,6) check (value > 0);
create domain currency_code as text
  check (value ~ '^[A-Z]{3}$');                                  -- ISO-4217, e.g. YER

comment on domain kg_delta is
  'Signed kilograms. Positive = stock in, negative = stock out.';
comment on domain money_amount is
  'Currency amounts. Never use float/double for money.';

-- ── Enumerations (closed vocabularies; adding values is a cheap migration) ─
-- «مصدر الصرف»: الطازج / المغلف — stock is tracked in two separate buckets.
create type stock_bucket as enum ('raw', 'packed');

-- What caused a stock movement.
create type movement_kind as enum (
  'receive',   -- استلام:  raw    +
  'pack_out',  -- تغليف:   raw    -   (الخام المستهلك)
  'pack_in',   -- تغليف:   packed +   (الناتج المغلف)
  'dispatch',  -- صرف:     raw or packed -
  'adjust'     -- تسوية جرد (either direction, requires a reason)
);

-- The posting state machine (review #5).
create type bond_status as enum ('draft', 'approved', 'posted', 'locked', 'reversed');

create type journal_status as enum ('draft', 'posted', 'reversed');

create type account_type as enum ('asset', 'liability', 'equity', 'revenue', 'expense');
create type partner_kind as enum ('supplier', 'customer', 'destination');

-- ── Settings (business timezone drives «إجمالي بضاعة اليوم») ────────────────
create table app_settings (
  key        text primary key,
  value      jsonb not null,
  updated_at timestamptz not null default now()
);

comment on table app_settings is
  'Small key/value config surface. Business timezone lives here.';

insert into app_settings (key, value) values
  ('business_timezone', '"Asia/Aden"'::jsonb),
  ('org_name_ar',       '"عمار بافضل"'::jsonb),
  ('base_currency',     '"YER"'::jsonb);

-- ── Business-day helper (review #12) ──────────────────────────────────────
-- A bond saved at 23:50 Aden time belongs to that Aden day, not to the UTC
-- day. Every daily/monthly KPI must use this function, never `now()::date`.
create or replace function app_business_date(p_ts timestamptz default now())
returns date
language plpgsql
stable
as $$
declare
  v_tz text;
begin
  select coalesce(value #>> '{}', 'Asia/Aden') into v_tz
  from app_settings where key = 'business_timezone';
  return (p_ts at time zone coalesce(v_tz, 'Asia/Aden'))::date;
end;
$$;

comment on function app_business_date(timestamptz) is
  'Business-day boundary in Asia/Aden. Use instead of now()::date.';

-- ── Actor / privilege helpers ─────────────────────────────────────────────
-- The API layer sets `set local app.actor_id = '<uuid>'` per request so
-- triggers and RPCs can attribute writes without trusting a client payload.
create or replace function app_actor() returns uuid
language sql stable as $$
  select nullif(current_setting('app.actor_id', true), '')::uuid;
$$;

-- Immutability escape hatch (review #5). Only elevated roles, or a server-side
-- session that explicitly opts in, may rewrite a posted document. An ordinary
-- client connecting as anon/authenticated/app_client can never satisfy this.
create or replace function app_privileged() returns boolean
language sql stable as $$
  select current_user in ('postgres', 'service_role', 'supabase_admin')
      or coalesce(current_setting('app.privileged', true) = 'on', false);
$$;

comment on function app_privileged() is
  'True for elevated roles only. Posted journals/bonds are immutable otherwise.';

-- ── Shared trigger: keep updated_at honest ────────────────────────────────
create or replace function app_touch_updated_at() returns trigger
language plpgsql as $$
begin
  new.updated_at := now();
  return new;
end;
$$;
