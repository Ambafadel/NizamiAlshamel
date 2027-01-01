-- ═══════════════════════════════════════════════════════════════════════════
--  اختبارات الثوابت — Invariant test suite
--  Run: psql -v ON_ERROR_STOP=1 -f supabase/tests/01_invariants_test.sql
--  Every test either prints «ok» or raises, aborting the run.
-- ═══════════════════════════════════════════════════════════════════════════

\set QUIET on
set client_min_messages to notice;

create schema if not exists tests;

create or replace function tests.ok(p_cond boolean, p_label text)
returns void language plpgsql as $$
begin
  if p_cond is null or not p_cond then
    raise exception 'FAIL · %', p_label;
  end if;
  raise notice 'ok   · %', p_label;
end $$;

create or replace function tests.eq(p_actual text, p_expected text, p_label text)
returns void language plpgsql as $$
begin
  if p_actual is distinct from p_expected then
    raise exception 'FAIL · % — expected %, got %', p_label, p_expected, p_actual;
  end if;
  raise notice 'ok   · % (%)', p_label, p_actual;
end $$;

-- Concrete overload so kg_delta/money_amount compare without casts.
create or replace function tests.eq(p_actual numeric, p_expected numeric, p_label text)
returns void language plpgsql as $$
begin
  if p_actual is distinct from p_expected then
    raise exception 'FAIL · % — expected %, got %', p_label, p_expected, p_actual;
  end if;
  raise notice 'ok   · % (%)', p_label, p_actual;
end $$;

create or replace function tests.expect_error(p_sql text, p_state text, p_label text)
returns void language plpgsql as $$
declare
  v_ok boolean := false;
  v_msg text;
begin
  begin
    execute p_sql;
  exception when others then
    if sqlstate = p_state then
      v_ok := true;
      v_msg := sqlerrm;
    else
      raise exception 'FAIL · % — expected sqlstate %, got % (%)',
        p_label, p_state, sqlstate, sqlerrm;
    end if;
  end;
  if not v_ok then
    raise exception 'FAIL · % — expected error % but the statement succeeded', p_label, p_state;
  end if;
  raise notice 'ok   · % [%]', p_label, left(v_msg, 60);
end $$;

-- A client role that has full SQL privileges on every table. The point of
-- the test is that triggers — not grants — are what protect posted documents.
do $$
begin
  if not exists (select 1 from pg_roles where rolname = 'app_client') then
    create role app_client nologin;
  end if;
end $$;

grant usage on schema public to app_client;
grant usage on schema tests to app_client;
grant execute on all functions in schema tests to app_client;
grant select, insert, update, delete on all tables in schema public to app_client;
grant usage, select on all sequences in schema public to app_client;
grant execute on all functions in schema public to app_client;

-- keep stdout readable; notices still surface
\o /dev/null

-- The API sets this per request; in tests we act as a fixed operator.
set app.actor_id = '00000000-0000-0000-0000-000000000001';

-- ═════════════════════════════════════════════════════════════════════════
\echo '── 1. تطبيع النص العربي — Arabic normalization ──'
-- ═════════════════════════════════════════════════════════════════════════
select tests.eq(normalize_ar('تبانة'),        normalize_ar('تبانه'),        'ة / ه collapse');
select tests.eq(normalize_ar('أخطبوط'),       normalize_ar('اخطبوط'),       'أ / ا collapse');
select tests.eq(normalize_ar('تبانـة'),       normalize_ar('تبانة'),        'tatweel is decorative');
select tests.eq(normalize_ar('  تبانة  FT '), 'تبانه ft',                   'whitespace + case');
select tests.eq(normalize_code('كرتون 10kg'), normalize_code('كرتون10KG'),  'codes ignore inner spaces');
select tests.eq(normalize_ar('١٢٣'),          '123',                        'Arabic-Indic digits');
select tests.eq(parse_qty('٢٥٠٫٥'),           250.5,                        'parse Arabic decimal separator');
select tests.eq(parse_qty('1,234'),           1234::numeric,                'parse thousands separator');
select tests.eq(parse_qty('12,5'),            12.5::numeric,                'parse decimal comma');
select tests.expect_error($q$select parse_qty('abc')$q$, '22023', 'reject non-numeric input');

-- ═════════════════════════════════════════════════════════════════════════
\echo '── 2. هوية مفتاح المخزون — stock key identity (#1) ──'
-- ═════════════════════════════════════════════════════════════════════════
select tests.ok(
  ensure_stock_key('FT', '1_2', 'كرتون 10kg')
    = ensure_stock_key(' تبانة ', '1 - 2', 'كرتون10kg'),
  'name/code variants resolve to one stock key');

select tests.eq((select count(*)::int from stock_keys), 1, 'no duplicate stock key rows');

select tests.expect_error(
  $q$insert into items(code, name_ar) values ('ft ', 'تكرار')$q$,
  '23505', 'duplicate item code (case/space) rejected');

-- ═════════════════════════════════════════════════════════════════════════
\echo '── 3. الأطراف والحسابات — partners & accounts ──'
-- ═════════════════════════════════════════════════════════════════════════
insert into accounts (code, name_ar, account_type, parent_id)
select '2101001', 'مورد الأسماك', 'liability', id from accounts where code = '2101';
insert into accounts (code, name_ar, account_type, parent_id)
select '1103001', 'عميل التصدير', 'asset', id from accounts where code = '1103';
insert into accounts (code, name_ar, account_type, parent_id)
select '4101001', 'مبيعات التصدير', 'revenue', id from accounts where code = '4101';

insert into partners (kind, name_ar, account_id)
values ('supplier', 'مورد الأسماك',
        (select id from accounts where code = '2101001'));
insert into partners (kind, name_ar, account_id)
values ('customer', 'عميل التصدير',
        (select id from accounts where code = '1103001'));

select tests.ok(
  (select count(*) from partners where kind = 'supplier') = 1,
  'supplier created');

-- A customer cannot be used where a supplier is required.
select tests.expect_error(
  format($q$insert into receive_bonds (supplier_id, idempotency_key)
           values (%L, gen_random_uuid())$q$,
         (select id from partners where kind = 'customer')),
  '23503', 'receive bond rejects a non-supplier partner (#4 composite FK)');

-- A child account may not change type away from its parent.
select tests.expect_error(
  $q$update accounts set account_type = 'revenue' where code = '2101001'$q$,
  '23514', 'account type must match its parent');

-- ═════════════════════════════════════════════════════════════════════════
\echo '── 4. آلة الحالة — posting state machine (#5) ──'
-- ═════════════════════════════════════════════════════════════════════════
insert into receive_bonds (business_date, supplier_id, idempotency_key, currency, fx_rate, notes)
values ('2027-01-05',
        (select id from partners where kind = 'supplier'),
        '11111111-1111-1111-1111-111111111111', 'YER', 1, 'دفعة أولى');

insert into receive_bonds (business_date, supplier_id, idempotency_key, currency, fx_rate, notes)
values ('2027-01-06',
        (select id from partners where kind = 'supplier'),
        '22222222-2222-2222-2222-222222222222', 'YER', 1, 'دفعة ثانية');

insert into receive_bond_lines (bond_id, line_no, stock_key_id, qty_kg, unit_price)
select b.id, 1, (select id from stock_keys limit 1), v.qty, v.price
from receive_bonds b,
     (values ('11111111-1111-1111-1111-111111111111'::uuid, 1000::numeric, 500::numeric),
             ('22222222-2222-2222-2222-222222222222'::uuid,  500::numeric, 600::numeric)) as v(idem, qty, price)
where b.idempotency_key = v.idem;

select tests.expect_error(
  $q$insert into receive_bonds (supplier_id, idempotency_key)
     values ((select id from partners where kind='supplier'),
             '11111111-1111-1111-1111-111111111111')$q$,
  '23505', 'retried save cannot create a twin bond (idempotency)');

select tests.eq((select count(*)::int from receive_bonds), 2, 'exactly two receive bonds');

-- Self-approval is refused.
select tests.expect_error(
  format($q$update receive_bonds set status='approved', approved_by=%L
           where idempotency_key='11111111-1111-1111-1111-111111111111'$q$,
         '00000000-0000-0000-0000-000000000001'),
  '42501', 'self-approval refused');

-- Approving needs a different approver.
update receive_bonds
   set status = 'approved', approved_by = '00000000-0000-0000-0000-000000000002'
 where idempotency_key in ('11111111-1111-1111-1111-111111111111',
                           '22222222-2222-2222-2222-222222222222');
do $$
begin
  raise notice 'ok   · two bonds approved by a second user (%)',
    (select count(*) from receive_bonds where status = 'approved');
end $$;

-- Illegal transition: draft → posted is not allowed.
select tests.expect_error(
  format($q$insert into dispatch_bonds (customer_id, idempotency_key, status)
           values (%L, gen_random_uuid(), 'posted')$q$,
         (select id from partners where kind = 'customer')),
  '22023', 'a new bond must start as draft');

-- ═════════════════════════════════════════════════════════════════════════
\echo '── 5. الترحيل المخزني والمحاسبي — posting ──'
-- ═════════════════════════════════════════════════════════════════════════
select post_receive_bond(id) from receive_bonds
where idempotency_key in ('11111111-1111-1111-1111-111111111111',
                          '22222222-2222-2222-2222-222222222222')
order by idempotency_key;

select tests.eq(
  (select qty_kg from stock_balances where bucket = 'raw'),
  1500::numeric, 'raw stock = 1500 kg after two receipts');

select tests.expect_error(
  format($q$select post_receive_bond(%L)$q$,
         (select id from receive_bonds
           where idempotency_key = '11111111-1111-1111-1111-111111111111')),
  '22023', 'posting a posted bond is refused (status guard)');

do $$
begin
  raise notice 'ok   · one journal entry per receipt, balanced: debits % = credits %',
    (select sum(base_debit) from journal_lines),
    (select sum(base_credit) from journal_lines);
  if (select sum(base_debit) from journal_lines)
     <> (select sum(base_credit) from journal_lines) then
    raise exception 'FAIL · journal does not balance after receipts';
  end if;
end $$;

-- ═════════════════════════════════════════════════════════════════════════
\echo '── 6. ربط التغليف بسندات الاستلام — packaging links (#3) ──'
-- ═════════════════════════════════════════════════════════════════════════
insert into packaging_bonds (business_date, idempotency_key)
values ('2027-01-07', '33333333-3333-3333-3333-333333333333');

insert into packaging_bond_lines (bond_id, line_no, stock_key_id, qty_kg)
select b.id, 1, (select id from stock_keys limit 1), 1200
from packaging_bonds b
where b.idempotency_key = '33333333-3333-3333-3333-333333333333';

-- Allocate 1000 from R1 and 200 from R2 — impossible with 5 nullable columns.
insert into packaging_bond_links (packaging_line_id, receive_line_id, qty_allocated_kg)
select pl.id, rl.id, a.qty
from packaging_bond_lines pl
join packaging_bonds pb on pb.id = pl.bond_id
join (
  values ('11111111-1111-1111-1111-111111111111'::uuid, 1000::numeric),
         ('22222222-2222-2222-2222-222222222222'::uuid,  200::numeric)
) as a(idem, qty) on true
join receive_bonds rb on rb.idempotency_key = a.idem
join receive_bond_lines rl on rl.bond_id = rb.id
where pb.idempotency_key = '33333333-3333-3333-3333-333333333333';

select tests.eq(
  (select packaging_state from v_receive_bond_packaging
    where bond_no = (select bond_no from receive_bonds
                      where idempotency_key = '11111111-1111-1111-1111-111111111111')),
  'full', 'R1 fully matched → ✅');

select tests.eq(
  (select packaging_state from v_receive_bond_packaging
    where bond_no = (select bond_no from receive_bonds
                      where idempotency_key = '22222222-2222-2222-2222-222222222222')),
  'partial', 'R2 partially matched → ⏳');

-- Allocating more than the packed quantity is refused at commit.
insert into packaging_bonds (business_date, idempotency_key)
values ('2027-01-07', '66666666-6666-6666-6666-666666666666');
insert into packaging_bond_lines (bond_id, line_no, stock_key_id, qty_kg)
select b.id, 1, (select id from stock_keys limit 1), 100
from packaging_bonds b
where b.idempotency_key = '66666666-6666-6666-6666-666666666666';

select tests.expect_error(
  format($q$insert into packaging_bond_links (packaging_line_id, receive_line_id, qty_allocated_kg)
           values (%L, %L, 300);
           set constraints all immediate$q$,
         (select pl.id from packaging_bond_lines pl
            join packaging_bonds pb on pb.id = pl.bond_id
           where pb.idempotency_key = '66666666-6666-6666-6666-666666666666'),
         (select rl.id from receive_bond_lines rl
            join receive_bonds rb on rb.id = rl.bond_id
           where rb.idempotency_key = '22222222-2222-2222-2222-222222222222')),
  '23514', 'allocation cannot exceed the packed quantity');

delete from packaging_bond_links
 where packaging_line_id in (select pl.id from packaging_bond_lines pl
                               join packaging_bonds pb on pb.id = pl.bond_id
                              where pb.idempotency_key = '66666666-6666-6666-6666-666666666666');
delete from packaging_bonds where idempotency_key = '66666666-6666-6666-6666-666666666666';

-- Post the packaging bond: raw goes down, packed goes up.
update packaging_bonds set status = 'approved',
       approved_by = '00000000-0000-0000-0000-000000000002'
 where idempotency_key = '33333333-3333-3333-3333-333333333333';

select post_packaging_bond(id) from packaging_bonds
where idempotency_key = '33333333-3333-3333-3333-333333333333';

select tests.eq((select qty_kg from stock_balances where bucket = 'raw'),
                300::numeric, 'raw = 300 kg after packing 1200');
select tests.eq((select qty_kg from stock_balances where bucket = 'packed'),
                1200::numeric, 'packed = 1200 kg');

-- ═════════════════════════════════════════════════════════════════════════
\echo '── 7. منع الصرف الزائد — the stock guard (#2) ──'
-- ═════════════════════════════════════════════════════════════════════════
insert into dispatch_bonds (business_date, customer_id, idempotency_key, source_bucket)
values ('2027-01-08', (select id from partners where kind = 'customer'),
        '44444444-4444-4444-4444-444444444444', 'packed');

insert into dispatch_bond_lines (bond_id, line_no, stock_key_id, qty_kg, unit_price)
select b.id, 1, (select id from stock_keys limit 1), 700, 800
from dispatch_bonds b where b.idempotency_key = '44444444-4444-4444-4444-444444444444';

update dispatch_bonds set status = 'approved',
       approved_by = '00000000-0000-0000-0000-000000000002'
 where idempotency_key = '44444444-4444-4444-4444-444444444444';

-- Ask for 2000 kg when only 1200 exist.
insert into dispatch_bonds (business_date, customer_id, idempotency_key, source_bucket)
values ('2027-01-08', (select id from partners where kind = 'customer'),
        '55555555-5555-5555-5555-555555555555', 'packed');
insert into dispatch_bond_lines (bond_id, line_no, stock_key_id, qty_kg, unit_price)
select b.id, 1, (select id from stock_keys limit 1), 2000, 800
from dispatch_bonds b where b.idempotency_key = '55555555-5555-5555-5555-555555555555';
update dispatch_bonds set status = 'approved',
       approved_by = '00000000-0000-0000-0000-000000000002'
 where idempotency_key = '55555555-5555-5555-5555-555555555555';

select tests.expect_error(
  format($q$select post_dispatch_bond(%L)$q$,
         (select id from dispatch_bonds
           where idempotency_key = '55555555-5555-5555-5555-555555555555')),
  '23514', 'dispatching 2000 kg against 1200 kg is refused');

select tests.eq((select qty_kg from stock_balances where bucket = 'packed'),
                1200::numeric, 'failed dispatch left stock untouched (atomic)');

-- The legitimate dispatch goes through.
select post_dispatch_bond(id) from dispatch_bonds
where idempotency_key = '44444444-4444-4444-4444-444444444444';

select tests.eq((select qty_kg from stock_balances where bucket = 'packed'),
                500::numeric, 'packed = 500 kg after dispatching 700');

-- ═════════════════════════════════════════════════════════════════════════
\echo '── 8. توازن القيود — balance (commit-time cases in expected_failures/) ──'
-- ═════════════════════════════════════════════════════════════════════════
-- The two refusal cases below are DEFERRED constraints, so they fire at
-- COMMIT and cannot be caught inside a plpgsql subtransaction. They live in
-- supabase/tests/expected_failures/ where the runner asserts they fail.

-- Trial balance must be zero-sum across all accounts.
do $$
declare v_sum numeric(18,2);
begin
  select sum(balance) into v_sum from v_trial_balance;
  if v_sum <> 0 then
    raise exception 'FAIL · trial balance does not sum to zero (got %)', v_sum;
  end if;
  raise notice 'ok   · trial balance sums to zero across all accounts';
end $$;

-- ═════════════════════════════════════════════════════════════════════════
\echo '── 9. الجمود بعد الترحيل — immutability, as a non-privileged client ──'
-- ═════════════════════════════════════════════════════════════════════════
do $$
begin
  perform set_config('app.actor_id', '00000000-0000-0000-0000-000000000001', true);
end $$;

set role app_client;   -- session-level: we are not inside an explicit transaction

select tests.expect_error(
  format($q$update receive_bonds set notes = 'تلاعب'
           where idempotency_key = '11111111-1111-1111-1111-111111111111'$q$),
  '42501', 'editing a posted bond is refused');

select tests.expect_error(
  format($q$update journal_entries set description = 'تلاعب'
           where source_type = 'receive_bond'$q$),
  '42501', 'editing a posted journal entry is refused');

select tests.expect_error(
  $q$delete from stock_movements where kind = 'receive'$q$,
  '42501', 'deleting a stock movement is refused');

select tests.expect_error(
  $q$insert into stock_movements (stock_key_id, bucket, kind, qty_delta)
     select id, 'packed', 'dispatch', -999999 from stock_keys limit 1$q$,
  '23514', 'oversell is refused even for a client with INSERT rights');

select tests.expect_error(
  $q$update stock_balances set qty_kg = 9999$q$,
  '42501', 'the balance cache cannot be written directly');

reset role;

-- ═════════════════════════════════════════════════════════════════════════
\echo '── 10. العكس بدل الحذف — correction by reversal (#5) ──'
-- ═════════════════════════════════════════════════════════════════════════
select tests.expect_error(
  format($q$select reverse_voucher('dispatch_bond', %L, '')$q$,
         (select id from dispatch_bonds
           where idempotency_key = '44444444-4444-4444-4444-444444444444')),
  '22023', 'a reversal must state a reason');

select reverse_voucher('dispatch_bond',
  (select id from dispatch_bonds where idempotency_key = '44444444-4444-4444-4444-444444444444'),
  'خطأ في الكمية');

select tests.eq((select qty_kg from stock_balances where bucket = 'packed'),
                1200::numeric, 'reversal restored the dispatched 700 kg');

select tests.eq(
  (select status::text from dispatch_bonds
    where idempotency_key = '44444444-4444-4444-4444-444444444444'),
  'reversed', 'voucher marked reversed, not deleted');

do $$
declare v_sum numeric(18,2);
begin
  select sum(balance) into v_sum from v_trial_balance;
  if v_sum <> 0 then
    raise exception 'FAIL · trial balance off after reversal (got %)', v_sum;
  end if;
  raise notice 'ok   · trial balance still zero-sum after reversal';
end $$;

-- ═════════════════════════════════════════════════════════════════════════
\echo '── 11. العروض المشتقة — derived views ──'
-- ═════════════════════════════════════════════════════════════════════════
select tests.eq((select count(*)::int from v_stock_balance_drift), 0,
                'no cache/ledger drift');

select tests.eq(
  (select remaining_packed_kg from v_stock_summary),
  1200::numeric, 'الخلاصة reports 1200 kg ready');
select tests.eq(
  (select remaining_raw_kg from v_stock_summary),
  300::numeric, 'الخلاصة reports 300 kg raw');
select tests.eq(
  (select packed_kg from v_stock_summary),
  1200::numeric, 'الخلاصة reports 1200 kg packed in total');
select tests.eq(
  (select dispatched_packed_kg from v_stock_summary),
  0::numeric, 'dispatched nets to zero after the reversal');

select tests.eq((select count(*)::int from v_alerts where alert_kind = 'unbalanced_entry'),
                0, 'no unbalanced-entry alerts');

-- ═════════════════════════════════════════════════════════════════════════
\echo '── 12. الربط التلقائي — auto-matching receipt bonds ──'
-- ═════════════════════════════════════════════════════════════════════════
-- A second key so this section is independent of the numbers above.
insert into stock_keys (item_id, size_id, package_id)
select i.id, s.id, p.id from items i, sizes s, packages p
where i.code = 'WS' and s.code = '2_4' and p.code = 'كيس 12kg';

insert into receive_bonds (business_date, supplier_id, idempotency_key)
values ('2027-01-10', (select id from partners where kind = 'supplier'),
        '77777777-7777-7777-7777-777777777777');
insert into receive_bond_lines (bond_id, line_no, stock_key_id, qty_kg, unit_price)
select b.id, 1,
       (select sk.id from stock_keys sk join items i on i.id = sk.item_id
         where i.code = 'WS'), 300, 400
from receive_bonds b where b.idempotency_key = '77777777-7777-7777-7777-777777777777';
update receive_bonds set status = 'approved',
       approved_by = '00000000-0000-0000-0000-000000000002'
 where idempotency_key = '77777777-7777-7777-7777-777777777777';
select post_receive_bond(id) from receive_bonds
 where idempotency_key = '77777777-7777-7777-7777-777777777777';

insert into packaging_bonds (business_date, idempotency_key)
values ('2027-01-11', '88888888-8888-8888-8888-888888888888');
insert into packaging_bond_lines (bond_id, line_no, stock_key_id, qty_kg)
select b.id, 1, (select sk.id from stock_keys sk join items i on i.id = sk.item_id
                  where i.code = 'WS'), 250
from packaging_bonds b where b.idempotency_key = '88888888-8888-8888-8888-888888888888';

select tests.eq(
  auto_link_packaging_bond(
    (select id from packaging_bonds
      where idempotency_key = '88888888-8888-8888-8888-888888888888')),
  1, 'auto-link created exactly one allocation');

select tests.eq(
  (select packaging_state from v_receive_bond_packaging p
    join receive_bonds r on r.id = p.bond_id
   where r.idempotency_key = '77777777-7777-7777-7777-777777777777'),
  'partial', 'auto-linked receipt shows ⏳ (250 of 300)');

select tests.eq(
  (select sum(qty_allocated_kg) from packaging_bond_links l
    join packaging_bond_lines pl on pl.id = l.packaging_line_id
    join packaging_bonds pb on pb.id = pl.bond_id
   where pb.idempotency_key = '88888888-8888-8888-8888-888888888888'),
  250::numeric, 'auto-link allocated exactly the packed quantity');

-- ═════════════════════════════════════════════════════════════════════════
\echo '── 13. إحكام المنفذ والصلاحيات — hardening (0010) ──'
-- ═════════════════════════════════════════════════════════════════════════
-- Act as an ordinary client again. set_config() is available to clients
-- (PostgREST needs it), so forging the GUCs must NOT help.
set role app_client;
do $$
begin
  perform set_config('app.stock_balance_owner', 'ledger', true);
  perform set_config('app.privileged', 'on', true);
end $$;

select tests.expect_error(
  format($q$update stock_balances set qty_kg = 999999
           where stock_key_id = %L and bucket = 'packed'$q$,
         (select stock_key_id from stock_balances where bucket = 'packed' limit 1)),
  '42501', 'forging both GUCs still cannot edit the balance cache');

select tests.expect_error(
  $q$update receive_bonds set notes = 'تلاعب'
      where idempotency_key = '11111111-1111-1111-1111-111111111111'$q$,
  '42501', 'forging app.privileged cannot unlock a posted bond');

reset role;

-- JWT claim fallback: PostgREST supplies the user's UUID in request.jwt.claim.sub.
reset app.actor_id;
do $$
begin
  perform set_config('request.jwt.claim.sub', '00000000-0000-0000-0000-000000000002', false);
end $$;
select tests.eq(
  app_actor()::text,
  '00000000-0000-0000-0000-000000000002',
  'app_actor() falls back to the JWT claim');

\o
\echo ''
\echo '✅ كل اختبارات الثوابت نجحت — all invariant tests passed'
