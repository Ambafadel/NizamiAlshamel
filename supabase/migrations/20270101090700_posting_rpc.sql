-- ═══════════════════════════════════════════════════════════════════════════
--  0008 · محرك الترحيل — Posting engine (bonds → stock + journal)
--  المراجعة: البند #5 (الترحيل، العكس، ومنع الازدواج)
--  Depends on: 0001–0007.
-- ═══════════════════════════════════════════════════════════════════════════
--
--  These functions are the ONLY supported way to affect stock or the ledger.
--  They are intentionally SECURITY INVOKER: every database trigger still
--  applies, so a bug in the RPC cannot bypass the stock guard or the
--  immutability rules. Role checks belong to the RLS layer (review item #8).

-- ── Helper: open a journal entry ──────────────────────────────────────────
create or replace function open_journal_entry(
  p_business_date date,
  p_description   text,
  p_source_type   text,
  p_source_id     uuid,
  p_currency      currency_code,
  p_fx_rate       fx_rate,
  p_actor         uuid
) returns uuid
language plpgsql
as $$
declare
  v_id uuid;
begin
  insert into journal_entries (
    business_date, description, status, source_type, source_id,
    currency, fx_rate, posted_by, posted_at, created_by
  ) values (
    p_business_date, p_description, 'posted', p_source_type, p_source_id,
    p_currency, p_fx_rate, p_actor, now(), p_actor
  )
  returning id into v_id;
  return v_id;
end;
$$;

-- ── استلام: مخزون مدين / المورد دائن ──────────────────────────────────────
create or replace function post_receive_bond(p_bond_id uuid, p_actor uuid default null)
returns uuid
language plpgsql
as $$
declare
  v_bond    receive_bonds%rowtype;
  v_actor   uuid := coalesce(p_actor, app_actor());
  v_total   numeric(18,2);
  v_supplier_account uuid;
  v_entry   uuid;
begin
  select * into v_bond from receive_bonds where id = p_bond_id for update;
  if not found then
    raise exception 'سند الاستلام غير موجود / receive bond % not found', p_bond_id
      using errcode = 'P0002';
  end if;
  if v_actor is null then
    raise exception 'المنفذ مطلوب للترحيل / an actor is required to post documents'
      using errcode = '22023';
  end if;
  if v_bond.status <> 'approved' then
    raise exception 'يجب اعتماد السند % قبل الترحيل (الحالة: %)',
      v_bond.bond_no, v_bond.status using errcode = '22023';
  end if;
  if not exists (select 1 from receive_bond_lines where bond_id = p_bond_id) then
    raise exception 'السند % بلا سطور / bond % has no lines', v_bond.bond_no, v_bond.bond_no
      using errcode = '22023';
  end if;

  -- Explicit idempotency check. Doing this before the INSERT (instead of
  -- relying on ON CONFLICT) matters: a BEFORE INSERT trigger would have
  -- already moved the balance by the time the conflict is detected.
  if exists (
    select 1 from stock_movements
    where source_type = 'receive_bond' and source_id = p_bond_id and kind = 'receive'
  ) then
    raise exception 'السند % سبق ترحيله مخزنياً / bond % already posted to stock',
      v_bond.bond_no, v_bond.bond_no using errcode = '23505';
  end if;

  insert into stock_movements (
    stock_key_id, bucket, kind, qty_delta, business_date,
    source_type, source_id, created_by
  )
  select l.stock_key_id, 'raw', 'receive', l.qty_kg, v_bond.business_date,
         'receive_bond', v_bond.id, v_actor
  from receive_bond_lines l
  where l.bond_id = v_bond.id
  -- Deterministic order prevents deadlocks between concurrent postings.
  order by l.stock_key_id;

  select coalesce(sum(round(l.qty_kg * l.unit_price, 2)), 0)
    into v_total
  from receive_bond_lines l where l.bond_id = v_bond.id;

  if v_total > 0 then
    select account_id into v_supplier_account
    from partners where id = v_bond.supplier_id;
    if v_supplier_account is null then
      v_supplier_account := account_for('supplier_payable');
    end if;

    v_entry := open_journal_entry(
      v_bond.business_date,
      'مشتريات — سند استلام ' || v_bond.bond_no,
      'receive_bond', v_bond.id, v_bond.currency, v_bond.fx_rate, v_actor
    );

    insert into journal_lines (entry_id, line_no, account_id, debit, credit, currency, fx_rate, memo) values
      (v_entry, 1, account_for('inventory'),        v_total, 0,       v_bond.currency, v_bond.fx_rate, 'مخزون'),
      (v_entry, 2, v_supplier_account,              0,       v_total, v_bond.currency, v_bond.fx_rate, 'حساب المورد');
  end if;

  update receive_bonds
     set status = 'posted', posted_by = v_actor, posted_at = now()
   where id = v_bond.id;

  return v_entry;
end;
$$;

-- ── تغليف: تحويل من الخام إلى المغلف ──────────────────────────────────────
create or replace function post_packaging_bond(p_bond_id uuid, p_actor uuid default null)
returns void
language plpgsql
as $$
declare
  v_bond  packaging_bonds%rowtype;
  v_actor uuid := coalesce(p_actor, app_actor());
begin
  select * into v_bond from packaging_bonds where id = p_bond_id for update;
  if not found then
    raise exception 'سند التغليف غير موجود / packaging bond % not found', p_bond_id
      using errcode = 'P0002';
  end if;
  if v_actor is null then
    raise exception 'المنفذ مطلوب للترحيل / an actor is required to post documents'
      using errcode = '22023';
  end if;
  if v_bond.status <> 'approved' then
    raise exception 'يجب اعتماد سند التغليف % قبل الترحيل (الحالة: %)',
      v_bond.bond_no, v_bond.status using errcode = '22023';
  end if;
  if not exists (select 1 from packaging_bond_lines where bond_id = p_bond_id) then
    raise exception 'السند % بلا سطور / bond % has no lines', v_bond.bond_no, v_bond.bond_no
      using errcode = '22023';
  end if;
  if exists (
    select 1 from stock_movements
    where source_type = 'packaging_bond' and source_id = p_bond_id and kind = 'pack_in'
  ) then
    raise exception 'سند التغليف % سبق ترحيله / packaging bond % already posted',
      v_bond.bond_no, v_bond.bond_no using errcode = '23505';
  end if;

  -- Consume raw first: if the raw balance is insufficient the guard raises
  -- here, before anything has been added to the packed bucket.
  insert into stock_movements (
    stock_key_id, bucket, kind, qty_delta, business_date,
    source_type, source_id, created_by
  )
  select coalesce(l.raw_stock_key_id, l.stock_key_id), 'raw', 'pack_out',
         -l.qty_kg, v_bond.business_date, 'packaging_bond', v_bond.id, v_actor
  from packaging_bond_lines l
  where l.bond_id = v_bond.id
  order by coalesce(l.raw_stock_key_id, l.stock_key_id);

  insert into stock_movements (
    stock_key_id, bucket, kind, qty_delta, business_date,
    source_type, source_id, created_by
  )
  select l.stock_key_id, 'packed', 'pack_in',
         l.qty_kg, v_bond.business_date, 'packaging_bond', v_bond.id, v_actor
  from packaging_bond_lines l
  where l.bond_id = v_bond.id
  order by l.stock_key_id;

  update packaging_bonds
     set status = 'posted', posted_by = v_actor, posted_at = now()
   where id = v_bond.id;
end;
$$;

-- ── صرف: مستحقات مدين / إيراد دائن + تكلفة المبيعات ──────────────────────
create or replace function post_dispatch_bond(p_bond_id uuid, p_actor uuid default null)
returns uuid
language plpgsql
as $$
declare
  v_bond     dispatch_bonds%rowtype;
  v_actor    uuid := coalesce(p_actor, app_actor());
  v_revenue  numeric(18,2);
  v_cogs     numeric(18,2);
  v_receivable uuid;
  v_entry    uuid;
  v_line     integer := 1;
begin
  select * into v_bond from dispatch_bonds where id = p_bond_id for update;
  if not found then
    raise exception 'سند الصرف غير موجود / dispatch bond % not found', p_bond_id
      using errcode = 'P0002';
  end if;
  if v_actor is null then
    raise exception 'المنفذ مطلوب للترحيل / an actor is required to post documents'
      using errcode = '22023';
  end if;
  if v_bond.status <> 'approved' then
    raise exception 'يجب اعتماد سند الصرف % قبل الترحيل (الحالة: %)',
      v_bond.bond_no, v_bond.status using errcode = '22023';
  end if;
  if not exists (select 1 from dispatch_bond_lines where bond_id = p_bond_id) then
    raise exception 'السند % بلا سطور / bond % has no lines', v_bond.bond_no, v_bond.bond_no
      using errcode = '22023';
  end if;
  if exists (
    select 1 from stock_movements
    where source_type = 'dispatch_bond' and source_id = p_bond_id and kind = 'dispatch'
  ) then
    raise exception 'السند % سبق صرفه مخزنياً / bond % already dispatched',
      v_bond.bond_no, v_bond.bond_no using errcode = '23505';
  end if;

  -- If any line exceeds the available balance, the guard raises the whole
  -- transaction: no partial dispatch can ever be committed.
  insert into stock_movements (
    stock_key_id, bucket, kind, qty_delta, business_date,
    source_type, source_id, created_by
  )
  select l.stock_key_id, v_bond.source_bucket, 'dispatch', -l.qty_kg,
         v_bond.business_date, 'dispatch_bond', v_bond.id, v_actor
  from dispatch_bond_lines l
  where l.bond_id = v_bond.id
  order by l.stock_key_id;

  select coalesce(sum(round(l.qty_kg * l.unit_price, 2)), 0) into v_revenue
  from dispatch_bond_lines l where l.bond_id = v_bond.id;

  select coalesce(sum(round(l.qty_kg * inventory_unit_cost(l.stock_key_id), 2)), 0) into v_cogs
  from dispatch_bond_lines l where l.bond_id = v_bond.id;

  if v_revenue > 0 or v_cogs > 0 then
    v_entry := open_journal_entry(
      v_bond.business_date,
      'مبيعات/تصدير — سند صرف ' || v_bond.bond_no,
      'dispatch_bond', v_bond.id, v_bond.currency, v_bond.fx_rate, v_actor
    );

    if v_revenue > 0 then
      select account_id into v_receivable from partners
      where id = coalesce(v_bond.customer_id, v_bond.destination_id);
      if v_receivable is null then
        v_receivable := account_for('ar');
      end if;

      insert into journal_lines (entry_id, line_no, account_id, debit, credit, currency, fx_rate, memo)
      values (v_entry, v_line, v_receivable, v_revenue, 0, v_bond.currency, v_bond.fx_rate, 'مدينون');
      v_line := v_line + 1;

      insert into journal_lines (entry_id, line_no, account_id, debit, credit, currency, fx_rate, memo)
      values (v_entry, v_line, account_for('sales_revenue'), 0, v_revenue, v_bond.currency, v_bond.fx_rate, 'إيراد');
      v_line := v_line + 1;
    end if;

    if v_cogs > 0 then
      insert into journal_lines (entry_id, line_no, account_id, debit, credit, currency, fx_rate, memo)
      values (v_entry, v_line, account_for('cogs'), v_cogs, 0, v_bond.currency, v_bond.fx_rate, 'تكلفة المبيعات');
      v_line := v_line + 1;

      insert into journal_lines (entry_id, line_no, account_id, debit, credit, currency, fx_rate, memo)
      values (v_entry, v_line, account_for('inventory'), 0, v_cogs, v_bond.currency, v_bond.fx_rate, 'مخزون');
    end if;
  end if;

  update dispatch_bonds
     set status = 'posted', posted_by = v_actor, posted_at = now()
   where id = v_bond.id;

  return v_entry;
end;
$$;

-- ── العكس: لا حذف ولا تعديل، فقط قيد عكسي ────────────────────────────────
create or replace function reverse_voucher(
  p_source_type text,
  p_bond_id     uuid,
  p_reason      text,
  p_actor       uuid default null
) returns uuid
language plpgsql
as $$
declare
  v_table  text;
  v_status bond_status;
  v_actor  uuid := coalesce(p_actor, app_actor());
  v_orig   uuid;
  v_rev    uuid;
  v_date   date := app_business_date();
begin
  v_table := case p_source_type
               when 'receive_bond'   then 'receive_bonds'
               when 'packaging_bond' then 'packaging_bonds'
               when 'dispatch_bond'  then 'dispatch_bonds'
             end;
  if v_table is null then
    raise exception 'نوع سند غير معروف / unknown source_type: %', p_source_type
      using errcode = '22023';
  end if;
  if p_reason is null or btrim(p_reason) = '' then
    raise exception 'سبب العكس مطلوب / reversal reason is required'
      using errcode = '22023';
  end if;

  execute format('select status from %I where id = $1 for update', v_table)
    into v_status using p_bond_id;

  if v_status is null then
    raise exception 'السند غير موجود / voucher % not found', p_bond_id using errcode = 'P0002';
  end if;
  if v_status <> 'posted' then
    raise exception 'لا يمكن عكس سند بحالة % / cannot reverse a % voucher', v_status, v_status
      using errcode = '22023';
  end if;

  -- Mirror every stock movement this voucher produced.
  insert into stock_movements (
    stock_key_id, bucket, kind, qty_delta, business_date,
    source_type, source_id, reverses_id, reason, created_by
  )
  select m.stock_key_id, m.bucket, m.kind, -m.qty_delta, v_date,
         p_source_type || '_reversal', p_bond_id, m.id, p_reason, v_actor
  from stock_movements m
  where m.source_type = p_source_type and m.source_id = p_bond_id
  order by m.stock_key_id, m.bucket;

  -- Mirror the journal entry with debits and credits swapped.
  select id into v_orig
  from journal_entries
  where source_type = p_source_type and source_id = p_bond_id and status = 'posted';

  if v_orig is not null then
    v_rev := open_journal_entry(
      v_date,
      'عكس — ' || p_reason,
      p_source_type || '_reversal', p_bond_id, 'YER', 1, v_actor
    );

    insert into journal_lines (entry_id, line_no, account_id, debit, credit, currency, fx_rate, memo)
    select v_rev, line_no, account_id, credit, debit, currency, fx_rate,
           'عكس: ' || coalesce(memo, '')
    from journal_lines
    where entry_id = v_orig
    order by line_no;

    update journal_entries
       set status = 'reversed', reversed_by = v_actor, reversed_at = now()
     where id = v_orig;
  end if;

  execute format(
    'update %I set status = $1, reversed_by = $2, reversed_at = now() where id = $3',
    v_table
  ) using 'reversed'::bond_status, v_actor, p_bond_id;

  return v_rev;
end;
$$;

-- ── الربط التلقائي — auto-match a packaging bond to receipts ───────────────
-- Allocates each packaging line against the oldest approved receipts of the
-- same stock key (FIFO by business date), so «مغلف جزئياً» happens naturally
-- instead of the operator hunting for open bonds by hand.
create or replace function auto_link_packaging_bond(p_bond_id uuid, p_actor uuid default null)
returns integer
language plpgsql
as $$
declare
  v_bond    packaging_bonds%rowtype;
  v_line    record;
  v_recv    record;
  v_need    numeric(18,3);
  v_avail   numeric(18,3);
  v_take    numeric(18,3);
  v_links   integer := 0;
begin
  select * into v_bond from packaging_bonds where id = p_bond_id for update;
  if not found then
    raise exception 'سند التغليف غير موجود / packaging bond % not found', p_bond_id
      using errcode = 'P0002';
  end if;
  if v_bond.status <> 'draft' then
    raise exception 'الربط التلقائي يعمل على المسودات فقط / auto-link only applies to drafts'
      using errcode = '22023';
  end if;

  for v_line in
    select l.id, l.stock_key_id, l.qty_kg
    from packaging_bond_lines l
    where l.bond_id = p_bond_id
    order by l.line_no
  loop
    select v_line.qty_kg - coalesce(sum(lk.qty_allocated_kg), 0)
      into v_need
    from packaging_bond_links lk
    where lk.packaging_line_id = v_line.id;

    for v_recv in
      select rl.id
      from receive_bond_lines rl
      join receive_bonds rb on rb.id = rl.bond_id
      where rl.stock_key_id = v_line.stock_key_id
        and rb.status in ('approved', 'posted')
      order by rb.business_date, rb.serial_no, rl.line_no
    loop
      exit when v_need <= 0;

      -- Recompute availability each time: an earlier packaging line in this
      -- same call may already have consumed part of this receipt.
      select rl.qty_kg - coalesce((
               select sum(lk.qty_allocated_kg) from packaging_bond_links lk
               where lk.receive_line_id = rl.id), 0)
        into v_avail
      from receive_bond_lines rl where rl.id = v_recv.id;

      continue when v_avail <= 0;

      v_take := least(v_need, v_avail);

      insert into packaging_bond_links (
        packaging_line_id, receive_line_id, qty_allocated_kg, created_by
      ) values (
        v_line.id, v_recv.id, v_take, coalesce(p_actor, app_actor())
      )
      on conflict (packaging_line_id, receive_line_id) do update
        set qty_allocated_kg = packaging_bond_links.qty_allocated_kg + excluded.qty_allocated_kg;

      v_need  := v_need - v_take;
      v_links := v_links + 1;
    end loop;
  end loop;

  return v_links;
end;
$$;

comment on function auto_link_packaging_bond(uuid, uuid) is
  'FIFO auto-match of a draft packaging bond against approved receipts.';
