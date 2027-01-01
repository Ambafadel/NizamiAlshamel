-- ═══════════════════════════════════════════════════════════════════════════
--  0004 · العملات والأطراف ودليل الحسابات — Currencies, partners, accounts
--  المراجعة: البند #4 (المال كـ NUMERIC) والبند #6 (سعر الصرف لكل سطر)
--  Depends on: 0001, 0002.
-- ═══════════════════════════════════════════════════════════════════════════

-- ── العملات ──────────────────────────────────────────────────────────────
create table currencies (
  code      currency_code primary key,
  name_ar   text not null,
  symbol    text,
  is_base   boolean not null default false,
  is_active boolean not null default true
);

create unique index currencies_single_base on currencies ((true)) where is_base;

insert into currencies (code, name_ar, symbol, is_base) values
  ('YER', 'ريال يمني',      '﷼',  true),
  ('USD', 'دولار أمريكي',   '$',   false),
  ('SAR', 'ريال سعودي',     'ر.س', false);

-- ── أسعار الصرف اليومية ──────────────────────────────────────────────────
-- One row per currency per business day. History is append-only so a past
-- report always recomputes with the rate that was in force then.
create table fx_rates (
  currency   currency_code not null references currencies (code),
  rate_date  date not null,
  rate       fx_rate not null,          -- units of base currency per 1 unit
  created_at timestamptz not null default now(),
  primary key (currency, rate_date)
);

comment on table fx_rates is
  'Units of base currency (YER) per one unit of `currency`, on `rate_date`.';

-- Latest rate on or before a date — never "today's rate" for a past document.
create or replace function fx_rate_on(p_currency currency_code, p_date date)
returns fx_rate
language plpgsql
stable
as $$
declare
  v_rate fx_rate;
begin
  if p_currency = 'YER' then
    return 1;
  end if;
  select rate into v_rate
  from fx_rates
  where currency = p_currency and rate_date <= p_date
  order by rate_date desc
  limit 1;
  if v_rate is null then
    raise exception 'لا يوجد سعر صرف للعملة % بتاريخ % / no FX rate for % on %',
      p_currency, p_date, p_currency, p_date using errcode = '22023';
  end if;
  return v_rate;
end;
$$;

-- ── دليل الحسابات (Chart of Accounts) ─────────────────────────────────────
create table accounts (
  id          uuid primary key default gen_random_uuid(),
  code        text not null,
  code_norm   text generated always as (normalize_code(code)) stored,
  name_ar     text not null,
  name_ar_norm text generated always as (normalize_ar(name_ar)) stored,
  account_type account_type not null,
  parent_id   uuid references accounts (id) on delete restrict,
  currency    currency_code references currencies (code),  -- null = any
  is_postable boolean not null default true,
  is_active   boolean not null default true,
  created_at  timestamptz not null default now(),
  updated_at  timestamptz not null default now(),
  constraint accounts_no_self_parent check (parent_id is distinct from id)
);

create unique index accounts_code_norm_uniq on accounts (code_norm);
create index accounts_parent_idx on accounts (parent_id);

create trigger accounts_touch before update on accounts
  for each row execute function app_touch_updated_at();

-- A child must inherit its parent's type: a revenue account can never hang
-- under «الأصول», which would silently corrupt the trial balance grouping.
create or replace function accounts_check_hierarchy() returns trigger
language plpgsql as $$
declare
  v_parent_type account_type;
begin
  if new.parent_id is not null then
    select account_type into v_parent_type from accounts where id = new.parent_id;
    if v_parent_type is null then
      raise exception 'الحساب الأب غير موجود / parent account not found'
        using errcode = '23503';
    end if;
    if v_parent_type <> new.account_type then
      raise exception 'نوع الحساب (%) لا يطابق نوع الأب (%) / type mismatch',
        new.account_type, v_parent_type using errcode = '23514';
    end if;
  end if;
  return new;
end;
$$;

create trigger accounts_hierarchy
  before insert or update of parent_id, account_type on accounts
  for each row execute function accounts_check_hierarchy();

-- ── ربط الحسابات الافتراضية بالعمليات ─────────────────────────────────────
-- The posting RPCs look accounts up by role, never by hardcoded id.
create table account_roles (
  role_key   text primary key,
  account_id uuid not null references accounts (id),
  updated_at timestamptz not null default now()
);

comment on table account_roles is
  'Maps business events to accounts: inventory, cogs, supplier_payable, ar,
   sales_revenue, cash, fx_gain, fx_loss, packaging_expense, ...';

create or replace function account_for(p_role_key text)
returns uuid
language plpgsql
stable
as $$
declare
  v_id uuid;
begin
  select account_id into v_id from account_roles where role_key = p_role_key;
  if v_id is null then
    raise exception 'لم يتم ربط الحساب المحاسبي «%» / account role % is not configured',
      p_role_key, p_role_key using errcode = '22023';
  end if;
  return v_id;
end;
$$;

-- ── الأطراف: موردون وعملاء وجهات ──────────────────────────────────────────
create table partners (
  id            uuid primary key default gen_random_uuid(),
  kind          partner_kind not null,
  code          text,
  code_norm     text generated always as (normalize_code(code)) stored,
  name_ar       text not null,
  name_ar_norm  text generated always as (normalize_ar(name_ar)) stored,
  phone         text,
  -- Each partner is linked to its own sub-account in the chart of accounts.
  account_id    uuid references accounts (id),
  is_active     boolean not null default true,
  created_at    timestamptz not null default now(),
  updated_at    timestamptz not null default now(),
  constraint partners_name_not_blank check (btrim(name_ar) <> ''),
  -- Needed so bonds can enforce "this FK must point at a supplier" (below).
  constraint partners_kind_id_unique unique (kind, id)
);

-- The same name may exist as both a supplier and a customer; never twice
-- within the same kind, regardless of alef/ta-marbuta/whitespace spelling.
create unique index partners_kind_name_uniq on partners (kind, name_ar_norm);
create unique index partners_kind_code_uniq on partners (kind, code_norm)
  where code_norm is not null;

create trigger partners_touch before update on partners
  for each row execute function app_touch_updated_at();
