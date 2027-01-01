-- ═══════════════════════════════════════════════════════════════════════════
--  0007 · القيود المزدوجة والترحيل — Double-entry journal & posting engine
--  المراجعة: البند #5 (لا يُرحَّل قيد غير متوازن، والسند المرحّل لا يُعدَّل)
--            البند #6 (سعر الصرف يُحفظ مع كل سطر)
--  Depends on: 0001–0006.
-- ═══════════════════════════════════════════════════════════════════════════

create sequence journal_entry_seq as bigint;

create table journal_entries (
  id              uuid primary key default gen_random_uuid(),
  serial_no       bigint not null default nextval('journal_entry_seq'),
  business_date   date not null default app_business_date(),
  entry_no        text generated always as (
                    'JV-' || extract(year from business_date)::int::text
                    || '-' || lpad(serial_no::text, 5, '0')
                  ) stored,
  description     text not null,
  status          journal_status not null default 'draft',
  -- Provenance: which bond produced this entry.
  source_type     text,
  source_id       uuid,
  currency        currency_code not null default 'YER',
  fx_rate         fx_rate not null default 1,
  idempotency_key uuid not null default gen_random_uuid(),
  created_by      uuid not null default app_actor(),
  created_at      timestamptz not null default now(),
  updated_at      timestamptz not null default now(),
  posted_by       uuid,
  posted_at       timestamptz,
  reversed_by     uuid,
  reversed_at     timestamptz,
  constraint journal_entries_serial_uniq unique (serial_no),
  constraint journal_entries_idem_uniq unique (idempotency_key)
);

create unique index journal_entries_no_uniq on journal_entries (entry_no);

-- One source document yields at most one live entry. A reversal gets its own
-- source_type suffix, so this cannot be bypassed by reversing and re-posting.
create unique index journal_entries_one_per_source
  on journal_entries (source_type, source_id)
  where source_id is not null and status <> 'reversed';

create index journal_entries_date_idx on journal_entries (business_date desc);

create table journal_lines (
  id          bigint generated always as identity primary key,
  entry_id    uuid not null references journal_entries (id) on delete cascade,
  line_no     integer not null,
  account_id  uuid not null references accounts (id),
  debit       money_amount not null default 0,
  credit      money_amount not null default 0,
  currency    currency_code not null,
  -- The rate in force when the document was posted is frozen on the line
  -- together with the date it came from. Never re-derive a past entry with
  -- today's rate (ADR-0005).
  fx_rate     fx_rate not null,
  rate_date   date not null default app_business_date(),
  base_debit  money_amount generated always as (round(debit * fx_rate, 2)) stored,
  base_credit money_amount generated always as (round(credit * fx_rate, 2)) stored,
  memo        text,
  constraint journal_lines_one_side check ((debit = 0) <> (credit = 0)),
  constraint journal_lines_non_negative check (debit >= 0 and credit >= 0),
  constraint journal_lines_line_uniq unique (entry_id, line_no)
);

create index journal_lines_entry_idx on journal_lines (entry_id);
create index journal_lines_account_idx on journal_lines (account_id);

-- ── لا قيد غير متوازن — balance is enforced by the database ────────────────
create or replace function journal_entry_balance_error(p_entry_id uuid)
returns text
language plpgsql
stable
as $$
declare
  v_debit   numeric(18,2);
  v_credit  numeric(18,2);
  v_lines   integer;
begin
  select coalesce(sum(base_debit), 0), coalesce(sum(base_credit), 0), count(*)
    into v_debit, v_credit, v_lines
  from journal_lines where entry_id = p_entry_id;

  if v_lines < 2 then
    return format('القيد يحتاج سطرين على الأقل (الموجود: %s) / entry needs at least 2 lines, has %s',
                  v_lines, v_lines);
  end if;
  if v_debit <> v_credit then
    return format('قيد غير متوازن: مدين %s ≠ دائن %s / unbalanced entry: debit %s ≠ credit %s',
                  v_debit, v_credit, v_debit, v_credit);
  end if;
  if v_debit = 0 then
    return 'القيد بقيمة صفر / zero-value entry';
  end if;
  return null;
end;
$$;

create or replace function assert_journal_balanced(p_entry_id uuid)
returns void
language plpgsql
stable
as $$
declare
  v_err text := journal_entry_balance_error(p_entry_id);
begin
  if v_err is not null then
    raise exception '%', v_err using errcode = '23514';
  end if;
end;
$$;

-- Deferred: validated at COMMIT, so lines may be inserted in any order.
create or replace function journal_lines_check_balance() returns trigger
language plpgsql
as $$
declare
  v_entry_id uuid := coalesce(new.entry_id, old.entry_id);
  v_status journal_status;
begin
  select status into v_status from journal_entries where id = v_entry_id;
  if v_status is null then
    return null;                       -- header deleted, cascade handles it
  end if;
  if v_status = 'posted' then
    perform assert_journal_balanced(v_entry_id);
  end if;
  return null;
end;
$$;

create constraint trigger journal_lines_balance
  after insert or update or delete on journal_lines
  deferrable initially deferred
  for each row execute function journal_lines_check_balance();

create or replace function journal_entries_check_balance() returns trigger
language plpgsql
as $$
begin
  if new.status = 'posted' then
    perform assert_journal_balanced(new.id);
  end if;
  return null;
end;
$$;

create constraint trigger journal_entries_balance
  after insert or update of status on journal_entries
  deferrable initially deferred
  for each row execute function journal_entries_check_balance();

-- ── Journal is append-only once posted ────────────────────────────────────
create or replace function journal_immutable_when_posted() returns trigger
language plpgsql as $$
begin
  if tg_op = 'DELETE' then
    if old.status = 'posted' and not app_privileged() then
      raise exception 'لا يُحذف قيد مرحّل / a posted entry cannot be deleted'
        using errcode = '42501';
    end if;
    return old;
  end if;

  if old.status = 'posted' and not app_privileged() then
    if new.status = 'reversed'
       and (to_jsonb(new) - 'status' - 'reversed_by' - 'reversed_at' - 'updated_at')
         = (to_jsonb(old) - 'status' - 'reversed_by' - 'reversed_at' - 'updated_at')
    then
      return new;
    end if;
    raise exception 'القيد % مرحّل ولا يُعدَّل / entry % is posted and immutable',
      old.entry_no, old.entry_no using errcode = '42501';
  end if;
  return new;
end;
$$;

create trigger a_journal_entries_immutable
  before update or delete on journal_entries
  for each row execute function journal_immutable_when_posted();

create trigger c_journal_entries_touch
  before update on journal_entries
  for each row execute function app_touch_updated_at();

create or replace function journal_lines_immutable() returns trigger
language plpgsql as $$
declare
  v_status journal_status;
begin
  select status into v_status from journal_entries where id = coalesce(new.entry_id, old.entry_id);
  if v_status = 'posted' and not app_privileged() then
    raise exception 'سطور القيد المرحّل غير قابلة للتعديل / lines of a posted entry are immutable'
      using errcode = '42501';
  end if;
  return coalesce(new, old);
end;
$$;

create trigger a_journal_lines_immutable
  before update or delete on journal_lines
  for each row execute function journal_lines_immutable();

-- ── متوسط تكلفة الشراء (لحساب تكلفة المبيعات) ─────────────────────────────
-- Weighted average of posted purchase prices. Deliberately simple; ADR-0005
-- records FIFO as the future upgrade path.
create or replace function inventory_unit_cost(p_stock_key_id uuid)
returns numeric(18,6)
language sql
stable
as $$
  select case
           when coalesce(sum(l.qty_kg), 0) > 0
             then round(sum(l.qty_kg * l.unit_price) / sum(l.qty_kg), 6)
           else 0
         end
  from receive_bond_lines l
  join receive_bonds b on b.id = l.bond_id
  where l.stock_key_id = p_stock_key_id
    and b.status in ('posted', 'locked');
$$;
