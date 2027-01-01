-- ═══════════════════════════════════════════════════════════════════════════
--  0005 · دفتر حركة المخزون والحماية من الصرف الزائد
--         Stock ledger + database-enforced stock guard
--  المراجعة: البند #2 (منع الصرف الزائد — سباق التزامن)
--            البند #4 (الأوزان NUMERIC)
--            البند #7 (الرصيد مشتق من الحركات)
--  Depends on: 0001, 0003.
-- ═══════════════════════════════════════════════════════════════════════════
--
--  MODEL (ADR-0006)
--  stock_movements is the *only* source of truth. Everything the business
--  calls a balance (المغلف، المصروف، المتبقي، المخزون الخام) is a sum over
--  this ledger. stock_balances is a trigger-maintained cache that exists for
--  speed and for one crucial trick: a row-level lock on it serialises
--  concurrent dispatches, so two warehouse users cannot both pass a check
--  that only exists in the app.

create table stock_movements (
  id             bigint generated always as identity primary key,
  stock_key_id   uuid not null references stock_keys (id),
  bucket         stock_bucket not null,          -- الطازج/الخام vs المغلف
  kind           movement_kind not null,
  qty_delta      kg_delta not null,              -- signed: +in / -out
  business_date  date not null default app_business_date(),
  occurred_at    timestamptz not null default now(),

  -- The document that caused this movement (bond, adjustment, import batch).
  source_type    text,
  source_id      uuid,

  -- Reversals are new rows pointing at the row they cancel (never an UPDATE).
  reverses_id    bigint references stock_movements (id),

  reason         text,                           -- required for 'adjust'
  created_by     uuid,
  device_id      text,
  created_at     timestamptz not null default now(),

  -- Sign, bucket and kind must agree; a 'dispatch' can never increase stock.
  -- A reversal (reverses_id set) mirrors the original movement and therefore
  -- carries its opposite sign while keeping the original kind — that is what
  -- lets «إجمالي المصروف» net out to zero after a reversal instead of
  -- reporting a phantom dispatch that no longer exists.
  constraint stock_movements_shape check (
    case
      when reverses_id is not null then qty_delta <> 0
      else case kind
             when 'receive'  then bucket = 'raw'    and qty_delta > 0
             when 'pack_out' then bucket = 'raw'    and qty_delta < 0
             when 'pack_in'  then bucket = 'packed' and qty_delta > 0
             when 'dispatch' then qty_delta < 0
             else qty_delta <> 0            -- 'adjust' may go either way
           end
    end
  ),
  constraint stock_movements_adjust_needs_reason check (
    kind <> 'adjust' or (reason is not null and btrim(reason) <> '')
  )
);

-- One document can contribute at most one movement per key/bucket/kind.
-- This is the last line of defence against double-posting a bond.
create unique index stock_movements_source_uniq
  on stock_movements (source_type, source_id, kind, stock_key_id, bucket)
  where source_id is not null;

create index stock_movements_key_date_idx
  on stock_movements (stock_key_id, business_date desc);
create index stock_movements_date_idx on stock_movements (business_date desc);
create index stock_movements_source_idx on stock_movements (source_type, source_id);

comment on table stock_movements is
  'Append-only stock ledger. Single source of truth for all balances.';

-- ── الرصيد كذاكرة مخبأة — Balance cache ───────────────────────────────────
create table stock_balances (
  stock_key_id uuid not null references stock_keys (id),
  bucket       stock_bucket not null,
  qty_kg       kg_delta not null default 0,
  updated_at   timestamptz not null default now(),
  primary key (stock_key_id, bucket),
  -- The invariant that makes «صرف أكثر من الرصيد» physically impossible.
  constraint stock_balances_non_negative check (qty_kg >= 0)
);

comment on table stock_balances is
  'Trigger-maintained cache of stock_movements. Never written by the app.';

-- ── Ledger is append-only ─────────────────────────────────────────────────
create or replace function stock_movements_immutable() returns trigger
language plpgsql as $$
begin
  if not app_privileged() then
    raise exception
      'دفتر المخزون غير قابل للتعديل أو الحذف؛ سجّل حركة عكسية / '
      'stock ledger is append-only: insert a reversing movement instead'
      using errcode = '42501';
  end if;
  return coalesce(new, old);
end;
$$;

create trigger stock_movements_no_update
  before update or delete on stock_movements
  for each row execute function stock_movements_immutable();

-- ── Only the ledger trigger may write the cache ───────────────────────────
create or replace function stock_balances_guard() returns trigger
language plpgsql as $$
begin
  if coalesce(current_setting('app.stock_balance_owner', true), '') <> 'ledger' then
    raise exception
      'لا يمكن تعديل الرصيد مباشرة؛ استخدم حركة مخزنية / '
      'stock_balances may only be written by the ledger trigger'
      using errcode = '42501';
  end if;
  return coalesce(new, old);
end;
$$;

create trigger stock_balances_no_direct_write
  before insert or update or delete on stock_balances
  for each row execute function stock_balances_guard();

-- ── THE GUARD (review #2) ─────────────────────────────────────────────────
-- Every movement passes through here. For outgoing movements we take a
-- FOR UPDATE lock on the balance row first: concurrent dispatchers queue up
-- instead of both reading the same stale balance and both succeeding.
create or replace function apply_stock_movement() returns trigger
language plpgsql as $$
declare
  v_available numeric(18,3);
begin
  perform set_config('app.stock_balance_owner', 'ledger', true);

  if new.qty_delta >= 0 then
    insert into stock_balances as sb (stock_key_id, bucket, qty_kg)
    values (new.stock_key_id, new.bucket, new.qty_delta)
    on conflict (stock_key_id, bucket) do update
      set qty_kg = sb.qty_kg + excluded.qty_kg,
          updated_at = now();
  else
    -- Serialise on the balance row. This lock is what the app-side check
    -- can never provide.
    select qty_kg into v_available
    from stock_balances
    where stock_key_id = new.stock_key_id and bucket = new.bucket
    for update;

    if v_available is null or v_available + new.qty_delta < 0 then
      raise exception
        'الرصيد غير كافٍ / insufficient stock — key %, bucket %, available %, requested %',
        new.stock_key_id, new.bucket, coalesce(v_available, 0), abs(new.qty_delta)
        using errcode = '23514',
              hint = 'راجع الرصيد المتاح أو استخدم صلاحية تسوية جرد';
    end if;

    update stock_balances
       set qty_kg = qty_kg + new.qty_delta,
           updated_at = now()
     where stock_key_id = new.stock_key_id and bucket = new.bucket;
  end if;

  return new;
end;
$$;

create trigger stock_movements_apply
  before insert on stock_movements
  for each row execute function apply_stock_movement();

-- ── Reconciliation: cache must always equal the ledger ────────────────────
-- Run nightly (pg_cron / external job). Any row returned here is data
-- corruption that must page someone, not be silently "fixed".
create or replace view v_stock_balance_drift as
select coalesce(l.stock_key_id, b.stock_key_id) as stock_key_id,
       coalesce(l.bucket, b.bucket)             as bucket,
       coalesce(l.ledger_qty, 0)               as ledger_qty,
       coalesce(b.qty_kg, 0)                   as cache_qty,
       coalesce(l.ledger_qty, 0) - coalesce(b.qty_kg, 0) as drift
from (
  select stock_key_id, bucket, sum(qty_delta) as ledger_qty
  from stock_movements
  group by stock_key_id, bucket
) l
full join stock_balances b
  on b.stock_key_id = l.stock_key_id and b.bucket = l.bucket
where coalesce(l.ledger_qty, 0) is distinct from coalesce(b.qty_kg, 0);

comment on view v_stock_balance_drift is
  'Must always be empty. Non-empty = cache/ledger divergence.';

-- ── تسوية الجرد ───────────────────────────────────────────────────────────
-- The only sanctioned way to move stock without a bond. Requires a reason
-- and a privileged session; recorded as a normal movement so it is visible.
create or replace function adjust_stock(
  p_stock_key_id uuid,
  p_bucket       stock_bucket,
  p_qty_delta    kg_delta,
  p_reason       text,
  p_actor        uuid default null
) returns bigint
language plpgsql
as $$
declare
  v_id bigint;
begin
  if not app_privileged() then
    raise exception 'تسوية الجرد تحتاج صلاحية / stock adjustment requires privilege'
      using errcode = '42501';
  end if;
  if p_reason is null or btrim(p_reason) = '' then
    raise exception 'سبب التسوية مطلوب / adjustment reason is required'
      using errcode = '22023';
  end if;

  insert into stock_movements (
    stock_key_id, bucket, kind, qty_delta, reason, created_by
  ) values (
    p_stock_key_id, p_bucket, 'adjust', p_qty_delta, p_reason,
    coalesce(p_actor, app_actor())
  ) returning id into v_id;

  return v_id;
end;
$$;

-- ── إعادة بناء الرصيد من الدفتر — Rebuild the cache ───────────────────────
-- The only sanctioned repair for a drifted cache. Never hand-edit
-- stock_balances: delete-and-reaggregate from the ledger instead.
create or replace function rebuild_stock_balances()
returns integer
language plpgsql
as $$
declare
  v_rows integer;
begin
  perform set_config('app.stock_balance_owner', 'ledger', true);

  delete from stock_balances where true;

  insert into stock_balances (stock_key_id, bucket, qty_kg)
  select stock_key_id, bucket, sum(qty_delta)
  from stock_movements
  group by stock_key_id, bucket;

  get diagnostics v_rows = row_count;
  return v_rows;
end;
$$;

comment on function rebuild_stock_balances() is
  'Regenerates the balance cache from the append-only ledger. Only repair path.';
