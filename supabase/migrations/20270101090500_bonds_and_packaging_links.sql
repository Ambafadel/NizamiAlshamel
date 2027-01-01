-- ═══════════════════════════════════════════════════════════════════════════
--  0006 · السندات المخزنية وربط التغليف — Bonds, packaging links, state machine
--  المراجعة: البند #3 (ربط الاستلام بالتغليف: جدول ربط بدل 5 أعمدة)
--            البند #5 (حالة ترحيل تُجمّد السند المعتمد)
--  Depends on: 0001–0005.
-- ═══════════════════════════════════════════════════════════════════════════

-- ── الترقيم التسلسلي (خادمي، وليس MAX()+1) ────────────────────────────────
create sequence receive_bond_seq   as bigint;
create sequence packaging_bond_seq as bigint;
create sequence dispatch_bond_seq  as bigint;

-- ── آلة الحالة والجمود — shared behaviour for all three bond tables ───────
-- Trigger names are prefixed a_/b_/c_ on purpose: PostgreSQL fires BEFORE
-- triggers in name order, so immutability is checked before transitions and
-- updated_at is touched last.

create or replace function bonds_immutable_when_posted() returns trigger
language plpgsql as $$
begin
  if tg_op = 'DELETE' then
    if old.status in ('posted', 'locked') and not app_privileged() then
      raise exception 'السند المعتمد لا يُحذف / a posted document cannot be deleted'
        using errcode = '42501';
    end if;
    return old;
  end if;

  if old.status in ('posted', 'locked') and not app_privileged() then
    -- The single permitted mutation: posted → reversed, touching only the
    -- reversal columns. Everything else must go through a reversing document.
    if new.status = 'reversed'
       and (to_jsonb(new) - 'status' - 'reversed_by' - 'reversed_at' - 'updated_at')
         = (to_jsonb(old) - 'status' - 'reversed_by' - 'reversed_at' - 'updated_at')
    then
      return new;
    end if;

    raise exception
      'السند % مرحّل ولا يمكن تعديله؛ أنشئ سنداً عكسياً / '
      'document % is posted and immutable — post a reversing entry instead',
      old.bond_no, old.bond_no
      using errcode = '42501',
            hint = 'التصحيح المحاسبي يكون بقيد عكسي، وليس بتعديل السند';
  end if;

  return new;
end;
$$;

create or replace function bonds_enforce_transition() returns trigger
language plpgsql as $$
declare
  v_ok boolean;
begin
  if tg_op = 'INSERT' then
    if new.status <> 'draft' then
      raise exception 'السند الجديد يبدأ كمسودة / a new document must start as draft'
        using errcode = '22023';
    end if;
    return new;
  end if;

  if new.status = old.status then
    return new;
  end if;

  v_ok := case
    when old.status = 'draft'    and new.status in ('approved') then true
    when old.status = 'approved' and new.status in ('posted', 'draft') then true
    when old.status = 'posted'   and new.status in ('reversed', 'locked') then true
    when old.status = 'locked'   and new.status in ('reversed') then true
    else false
  end;

  if not v_ok then
    raise exception 'انتقال حالة غير مسموح: % ← % / illegal transition % → %',
      old.status, new.status, old.status, new.status
      using errcode = '22023';
  end if;

  -- Approval must be attributable and must not be self-approval.
  if new.status = 'approved' then
    if new.approved_by is null then
      raise exception 'الاعتماد يتطلب تحديد المعتمِد / approved_by is required'
        using errcode = '23502';
    end if;
    if new.approved_by = new.created_by then
      raise exception 'لا يجوز اعتماد السند من منشئه / self-approval is not allowed'
        using errcode = '42501';
    end if;
    new.approved_at := coalesce(new.approved_at, now());
  end if;

  if new.status = 'posted' then
    if new.posted_by is null then
      raise exception 'الترحيل يتطلب تحديد المنفذ / posted_by is required'
        using errcode = '23502';
    end if;
    new.posted_at := coalesce(new.posted_at, now());
  end if;

  if new.status = 'reversed' then
    if new.reversed_by is null then
      raise exception 'العكس يتطلب تحديد المنفذ / reversed_by is required'
        using errcode = '23502';
    end if;
    new.reversed_at := coalesce(new.reversed_at, now());
  end if;

  return new;
end;
$$;

-- ── سندات الاستلام ────────────────────────────────────────────────────────
create table receive_bonds (
  id              uuid primary key default gen_random_uuid(),
  serial_no       bigint not null default nextval('receive_bond_seq'),
  business_date   date not null default app_business_date(),
  bond_no         text generated always as (
    'R-' || extract(year from business_date)::int::text
    || '-' || lpad(serial_no::text, 5, '0')
  ) stored,
  supplier_id     uuid not null,
  -- Forces the FK to point at a supplier, not at a customer (composite FK).
  supplier_kind   partner_kind not null generated always as ('supplier'::partner_kind) stored,
  status          bond_status not null default 'draft',
  currency        currency_code not null default 'YER',
  fx_rate         fx_rate not null default 1,
  idempotency_key uuid not null,
  notes           text,
  created_by      uuid not null default app_actor(),
  created_at      timestamptz not null default now(),
  updated_at      timestamptz not null default now(),
  approved_by     uuid,
  approved_at     timestamptz,
  posted_by       uuid,
  posted_at       timestamptz,
  reversed_by     uuid,
  reversed_at     timestamptz,
  constraint receive_bonds_supplier_fk
    foreign key (supplier_kind, supplier_id) references partners (kind, id),
  constraint receive_bonds_serial_uniq unique (serial_no),
  -- Idempotency: a retried save returns the existing bond, never a twin.
  constraint receive_bonds_idempotency_uniq unique (idempotency_key)
);

create unique index receive_bonds_no_uniq on receive_bonds (bond_no);
create index receive_bonds_date_idx on receive_bonds (business_date desc);
create index receive_bonds_supplier_idx on receive_bonds (supplier_id);

create trigger a_receive_bonds_immutable
  before update or delete on receive_bonds
  for each row execute function bonds_immutable_when_posted();
create trigger b_receive_bonds_transition
  before insert or update on receive_bonds
  for each row execute function bonds_enforce_transition();
create trigger c_receive_bonds_touch
  before update on receive_bonds
  for each row execute function app_touch_updated_at();

create table receive_bond_lines (
  id           uuid primary key default gen_random_uuid(),
  bond_id      uuid not null references receive_bonds (id) on delete cascade,
  line_no      integer not null,
  stock_key_id uuid not null references stock_keys (id),
  qty_kg       kg_qty not null,
  unit_price   money_amount not null default 0,
  amount       money_amount generated always as (round(qty_kg * unit_price, 2)) stored,
  constraint receive_lines_qty_positive check (qty_kg > 0),
  constraint receive_lines_bond_key_uniq unique (bond_id, stock_key_id)
);

create index receive_bond_lines_key_idx on receive_bond_lines (stock_key_id);

-- ── سندات التغليف ─────────────────────────────────────────────────────────
create table packaging_bonds (
  id              uuid primary key default gen_random_uuid(),
  serial_no       bigint not null default nextval('packaging_bond_seq'),
  business_date   date not null default app_business_date(),
  bond_no         text generated always as (
    'P-' || extract(year from business_date)::int::text
    || '-' || lpad(serial_no::text, 5, '0')
  ) stored,
  status          bond_status not null default 'draft',
  idempotency_key uuid not null,
  notes           text,
  created_by      uuid not null default app_actor(),
  created_at      timestamptz not null default now(),
  updated_at      timestamptz not null default now(),
  approved_by     uuid,
  approved_at     timestamptz,
  posted_by       uuid,
  posted_at       timestamptz,
  reversed_by     uuid,
  reversed_at     timestamptz,
  constraint packaging_bonds_serial_uniq unique (serial_no),
  constraint packaging_bonds_idempotency_uniq unique (idempotency_key)
);

create unique index packaging_bonds_no_uniq on packaging_bonds (bond_no);
create index packaging_bonds_date_idx on packaging_bonds (business_date desc);

create trigger a_packaging_bonds_immutable
  before update or delete on packaging_bonds
  for each row execute function bonds_immutable_when_posted();
create trigger b_packaging_bonds_transition
  before insert or update on packaging_bonds
  for each row execute function bonds_enforce_transition();
create trigger c_packaging_bonds_touch
  before update on packaging_bonds
  for each row execute function app_touch_updated_at();

create table packaging_bond_lines (
  id                uuid primary key default gen_random_uuid(),
  bond_id           uuid not null references packaging_bonds (id) on delete cascade,
  line_no           integer not null,
  stock_key_id      uuid not null references stock_keys (id),  -- الناتج المغلف
  -- The raw input. Defaults to the same key; set it only when the raw stock
  -- is tracked under a different package than the packed output.
  raw_stock_key_id  uuid references stock_keys (id),
  qty_kg            kg_qty not null,                            -- الكمية المُغلفة
  notes             text,
  constraint packaging_lines_qty_positive check (qty_kg > 0),
  constraint packaging_lines_bond_key_uniq unique (bond_id, stock_key_id)
);

create index packaging_bond_lines_key_idx on packaging_bond_lines (stock_key_id);

-- ── ربط التغليف بسندات الاستلام (البند #3) ────────────────────────────────
-- Replaces the «سند استلام 1..5» columns with a proper join table. The Excel
-- shows five slots; that is a UI constraint. Here N links are supported and
-- each one carries its own allocated quantity, which is what makes partial
-- matching possible («مغلف جزئياً»).
create table packaging_bond_links (
  id                  uuid primary key default gen_random_uuid(),
  packaging_line_id   uuid not null references packaging_bond_lines (id) on delete cascade,
  receive_line_id     uuid not null references receive_bond_lines (id) on delete cascade,
  qty_allocated_kg    kg_qty not null,
  created_by          uuid default app_actor(),
  created_at          timestamptz not null default now(),
  constraint packaging_links_qty_positive check (qty_allocated_kg > 0),
  constraint packaging_links_uniq unique (packaging_line_id, receive_line_id)
);

create index packaging_links_receive_line_idx on packaging_bond_links (receive_line_id);

-- Max receive bonds per packaging bond (spec says 5) — configurable, not
-- hardcoded, and enforced in the same deferred check as the quantities.
insert into app_settings (key, value)
values ('max_receive_links_per_packaging', '5'::jsonb)
on conflict (key) do nothing;

-- Deferred validation: runs at COMMIT so links can be inserted in any order.
create or replace function check_packaging_links() returns trigger
language plpgsql as $$
declare
  v_pack_line_id  uuid := coalesce(new.packaging_line_id, old.packaging_line_id);
  v_recv_line_id  uuid := coalesce(new.receive_line_id, old.receive_line_id);
  v_bond_id       uuid;
  v_packed_qty    numeric(18,3);
  v_allocated     numeric(18,3);
  v_received_qty  numeric(18,3);
  v_recv_alloc    numeric(18,3);
  v_distinct      integer;
  v_max           integer;
begin
  select bond_id, qty_kg into v_bond_id, v_packed_qty
  from packaging_bond_lines where id = v_pack_line_id;

  select coalesce(sum(qty_allocated_kg), 0) into v_allocated
  from packaging_bond_links where packaging_line_id = v_pack_line_id;

  if v_allocated > v_packed_qty then
    raise exception
      'الموزَّع على سندات الاستلام (%) أكبر من الكمية المغلفة (%) / '
      'allocated % exceeds packed quantity %',
      v_allocated, v_packed_qty, v_allocated, v_packed_qty
      using errcode = '23514';
  end if;

  select qty_kg into v_received_qty from receive_bond_lines where id = v_recv_line_id;

  select coalesce(sum(qty_allocated_kg), 0) into v_recv_alloc
  from packaging_bond_links where receive_line_id = v_recv_line_id;

  if v_recv_alloc > v_received_qty then
    raise exception
      'سطر الاستلام مغطّى بأكثر من كميته: موزَّع % من % / '
      'receive line over-allocated: % of %',
      v_recv_alloc, v_received_qty, v_recv_alloc, v_received_qty
      using errcode = '23514';
  end if;

  -- The receive bond being matched must be approved first.
  if not exists (
    select 1
    from packaging_bond_links l
    join receive_bond_lines rl on rl.id = l.receive_line_id
    join receive_bonds rb on rb.id = rl.bond_id
    where rl.id = v_recv_line_id
      and rb.status in ('approved', 'posted', 'locked')
  ) then
    raise exception 'لا يمكن مطابقة سند استلام غير معتمد / receive bond must be approved first'
      using errcode = '23514';
  end if;

  -- Configurable cap on how many receive bonds one packaging bond may match.
  select coalesce((value #>> '{}')::int, 5) into v_max
  from app_settings where key = 'max_receive_links_per_packaging';

  select count(distinct rl.bond_id) into v_distinct
  from packaging_bond_links l
  join packaging_bond_lines pl on pl.id = l.packaging_line_id
  join receive_bond_lines rl on rl.id = l.receive_line_id
  where pl.bond_id = v_bond_id;

  if v_max is not null and v_distinct > v_max then
    raise exception 'لا يمكن ربط أكثر من % سند استلام بسند تغليف واحد (المحاولة: %)',
      v_max, v_distinct using errcode = '23514';
  end if;

  return null;
end;
$$;

create constraint trigger packaging_links_validate
  after insert or update or delete on packaging_bond_links
  deferrable initially deferred
  for each row execute function check_packaging_links();

-- ── سندات الصرف ───────────────────────────────────────────────────────────
create table dispatch_bonds (
  id              uuid primary key default gen_random_uuid(),
  serial_no       bigint not null default nextval('dispatch_bond_seq'),
  business_date   date not null default app_business_date(),
  bond_no         text generated always as (
    'D-' || extract(year from business_date)::int::text
    || '-' || lpad(serial_no::text, 5, '0')
  ) stored,
  -- الجهة: عميل (بيع) أو جهة أخرى (حاوية تصدير / سوق محلي).
  customer_id     uuid,
  destination_id  uuid,
  customer_kind    partner_kind generated always as ('customer'::partner_kind) stored,
  destination_kind partner_kind generated always as ('destination'::partner_kind) stored,
  source_bucket   stock_bucket not null default 'packed',   -- مصدر الصرف
  status          bond_status not null default 'draft',
  currency        currency_code not null default 'YER',
  fx_rate         fx_rate not null default 1,
  idempotency_key uuid not null,
  notes           text,
  created_by      uuid not null default app_actor(),
  created_at      timestamptz not null default now(),
  updated_at      timestamptz not null default now(),
  approved_by     uuid,
  approved_at     timestamptz,
  posted_by       uuid,
  posted_at       timestamptz,
  reversed_by     uuid,
  reversed_at     timestamptz,
  constraint dispatch_bonds_customer_fk
    foreign key (customer_kind, customer_id) references partners (kind, id),
  constraint dispatch_bonds_destination_fk
    foreign key (destination_kind, destination_id) references partners (kind, id),
  -- Exactly one recipient: a sale to a customer, or a shipment to a
  -- destination. Never both, never neither.
  constraint dispatch_bonds_single_recipient check (
    (customer_id is not null and destination_id is null)
    or (customer_id is null and destination_id is not null)
  ),
  constraint dispatch_bonds_serial_uniq unique (serial_no),
  constraint dispatch_bonds_idempotency_uniq unique (idempotency_key)
);

create unique index dispatch_bonds_no_uniq on dispatch_bonds (bond_no);
create index dispatch_bonds_date_idx on dispatch_bonds (business_date desc);

create trigger a_dispatch_bonds_immutable
  before update or delete on dispatch_bonds
  for each row execute function bonds_immutable_when_posted();
create trigger b_dispatch_bonds_transition
  before insert or update on dispatch_bonds
  for each row execute function bonds_enforce_transition();
create trigger c_dispatch_bonds_touch
  before update on dispatch_bonds
  for each row execute function app_touch_updated_at();

create table dispatch_bond_lines (
  id           uuid primary key default gen_random_uuid(),
  bond_id      uuid not null references dispatch_bonds (id) on delete cascade,
  line_no      integer not null,
  stock_key_id uuid not null references stock_keys (id),
  qty_kg       kg_qty not null,
  unit_price   money_amount not null default 0,
  amount       money_amount generated always as (round(qty_kg * unit_price, 2)) stored,
  constraint dispatch_lines_qty_positive check (qty_kg > 0),
  constraint dispatch_lines_bond_key_uniq unique (bond_id, stock_key_id)
);

-- ── Lines inherit immutability from their header ──────────────────────────
create or replace function bond_lines_immutable() returns trigger
language plpgsql as $$
declare
  v_status bond_status;
  v_bond_id uuid := coalesce(new.bond_id, old.bond_id);
  v_table text := tg_argv[0];
begin
  execute format('select status from %I where id = $1', v_table)
    into v_status using v_bond_id;
  if v_status in ('posted', 'locked') and not app_privileged() then
    raise exception 'سندات % مرحّلة: لا يمكن تعديل سطورها / lines of a posted document are immutable',
      v_table using errcode = '42501';
  end if;
  return coalesce(new, old);
end;
$$;

create trigger a_receive_lines_immutable
  before insert or update or delete on receive_bond_lines
  for each row execute function bond_lines_immutable('receive_bonds');
create trigger a_packaging_lines_immutable
  before insert or update or delete on packaging_bond_lines
  for each row execute function bond_lines_immutable('packaging_bonds');
create trigger a_dispatch_lines_immutable
  before insert or update or delete on dispatch_bond_lines
  for each row execute function bond_lines_immutable('dispatch_bonds');
