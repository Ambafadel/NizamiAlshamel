-- ═══════════════════════════════════════════════════════════════════════════
--  0009 · العروض المشتقة — Derived views (الخلاصة، لوحة التحكم، التنبيهات)
--  المراجعة: البند #7 (كل شيء مشتق يُحسب، ولا يُخزَّن نسخةً ثانية)
--            البند #12 (يوم/شهر العمل بتوقيت عدن)
--  Depends on: 0001–0008.
-- ═══════════════════════════════════════════════════════════════════════════
--
--  Nothing below is stored. «إجمالي المغلف» و«المتبقي» و«حالة السند» are all
--  sums over stock_movements and packaging_bond_links, so they can never
--  disagree with the documents that produced them.

-- ── الخلاصة والأرصدة ─────────────────────────────────────────────────────
create or replace view v_stock_summary as
select
  sk.id                                   as stock_key_id,
  sk.display_key,
  i.name_ar                               as item_name_ar,
  i.code                                  as item_code,
  s.code                                  as size_code,
  p.code                                  as package_code,
  p.net_weight_kg,
  -- المستلم
  coalesce(sum(m.qty_delta) filter (where m.kind = 'receive'), 0)          as received_kg,
  -- المستهلك من الاستلام في التغليف
  coalesce(-sum(m.qty_delta) filter (where m.kind = 'pack_out'), 0)        as raw_consumed_kg,
  -- إجمالي المغلف
  coalesce(sum(m.qty_delta) filter (where m.kind = 'pack_in'), 0)          as packed_kg,
  -- إجمالي المصروف (من المغلف / من الطازج)
  coalesce(-sum(m.qty_delta) filter (where m.kind = 'dispatch' and m.bucket = 'packed'), 0)
                                                                           as dispatched_packed_kg,
  coalesce(-sum(m.qty_delta) filter (where m.kind = 'dispatch' and m.bucket = 'raw'), 0)
                                                                           as dispatched_raw_kg,
  -- المتبقي بالمخزن (جاهز) والمخزون الخام
  coalesce(sum(m.qty_delta) filter (where m.bucket = 'packed'), 0)         as remaining_packed_kg,
  coalesce(sum(m.qty_delta) filter (where m.bucket = 'raw'), 0)            as remaining_raw_kg
from stock_keys sk
join items i    on i.id = sk.item_id
join sizes s    on s.id = sk.size_id
join packages p on p.id = sk.package_id
left join stock_movements m on m.stock_key_id = sk.id
group by sk.id, sk.display_key, i.name_ar, i.code, s.code, p.code, p.net_weight_kg;

comment on view v_stock_summary is
  'شيت الخلاصة: المستلم، المغلف، المصروف، المتبقي لكل مفتاح. Derived.';

-- ── حالة التغليف لكل سند استلام (❌ ⏳ ✅) ─────────────────────────────────
-- Derived, never stored: a stored status column is exactly the kind of
-- duplicate that drifts the first time a write path forgets to update it.
create or replace view v_receive_bond_packaging as
select
  b.id                                   as bond_id,
  b.bond_no,
  b.business_date,
  b.status                               as bond_status,
  pt.name_ar                             as supplier_name_ar,
  coalesce(lines.received_kg, 0)         as received_kg,
  coalesce(alloc.allocated_kg, 0)        as allocated_kg,
  coalesce(lines.received_kg, 0) - coalesce(alloc.allocated_kg, 0) as remaining_kg,
  case
    when coalesce(alloc.allocated_kg, 0) = 0 then 'unpacked'
    when coalesce(alloc.allocated_kg, 0) < coalesce(lines.received_kg, 0) then 'partial'
    else 'full'
  end                                    as packaging_state,
  case
    when coalesce(alloc.allocated_kg, 0) = 0 then '❌'
    when coalesce(alloc.allocated_kg, 0) < coalesce(lines.received_kg, 0) then '⏳'
    else '✅'
  end                                    as packaging_icon
from receive_bonds b
join partners pt on pt.id = b.supplier_id
left join (
  select bond_id, sum(qty_kg) as received_kg
  from receive_bond_lines group by bond_id
) lines on lines.bond_id = b.id
left join (
  select rl.bond_id, sum(l.qty_allocated_kg) as allocated_kg
  from packaging_bond_links l
  join receive_bond_lines rl on rl.id = l.receive_line_id
  group by rl.bond_id
) alloc on alloc.bond_id = b.id;

-- ── سندات التغليف مع سندات الاستلام المرتبطة (بديل الأعمدة 1..5) ──────────
create or replace view v_packaging_bond_links as
select
  pb.id                     as packaging_bond_id,
  pb.bond_no                as packaging_bond_no,
  row_number() over (partition by pb.id order by rb.business_date, rb.serial_no)
                            as slot,                 -- 1..N, يُعرض كـ 1..5
  rb.id                     as receive_bond_id,
  rb.bond_no                as receive_bond_no,
  rb.business_date          as receive_date,
  sum(l.qty_allocated_kg)   as allocated_kg
from packaging_bonds pb
join packaging_bond_lines pl on pl.bond_id = pb.id
join packaging_bond_links l  on l.packaging_line_id = pl.id
join receive_bond_lines rl   on rl.id = l.receive_line_id
join receive_bonds rb        on rb.id = rl.bond_id
group by pb.id, pb.bond_no, rb.id, rb.bond_no, rb.business_date, rb.serial_no;

-- ── لوحة التحكم: مؤشرات اليوم والشهر ─────────────────────────────────────
create or replace view v_dashboard_kpi as
select
  app_business_date()                                        as business_date,
  coalesce(sum(m.qty_delta) filter (
    where m.kind = 'pack_in' and m.business_date = app_business_date()), 0)     as packed_today_kg,
  coalesce(sum(m.qty_delta) filter (
    where m.kind = 'pack_in'
      and m.business_date >= date_trunc('month', app_business_date())::date), 0) as packed_month_kg,
  coalesce(sum(m.qty_delta) filter (
    where m.kind = 'receive' and m.business_date = app_business_date()), 0)     as received_today_kg,
  coalesce(sum(m.qty_delta) filter (
    where m.kind = 'receive'
      and m.business_date >= date_trunc('month', app_business_date())::date), 0) as received_month_kg,
  coalesce(-sum(m.qty_delta) filter (
    where m.kind = 'dispatch' and m.business_date = app_business_date()), 0)    as dispatched_today_kg,
  coalesce(-sum(m.qty_delta) filter (
    where m.kind = 'dispatch'
      and m.business_date >= date_trunc('month', app_business_date())::date), 0) as dispatched_month_kg
from stock_movements m;

-- ── اتجاه الحركة الشهرية ─────────────────────────────────────────────────
create or replace view v_monthly_trend as
select
  date_trunc('month', m.business_date)::date                                as month,
  coalesce(sum(m.qty_delta) filter (where m.kind = 'receive'), 0)           as received_kg,
  coalesce(sum(m.qty_delta) filter (where m.kind = 'pack_in'), 0)           as packed_kg,
  coalesce(-sum(m.qty_delta) filter (where m.kind = 'dispatch'), 0)         as dispatched_kg
from stock_movements m
group by date_trunc('month', m.business_date)
order by 1 desc;

-- ── أعلى الأصناف الجاهزة في المخزن ───────────────────────────────────────
create or replace view v_top_ready_items as
select sk.id as stock_key_id, sk.display_key, b.qty_kg as ready_kg
from stock_balances b
join stock_keys sk on sk.id = b.stock_key_id
where b.bucket = 'packed' and b.qty_kg > 0
order by b.qty_kg desc;

-- ── بطاقة التنبيهات (قابلة للنقر: كل تنبيه يحمل مرجعه) ────────────────────
create or replace view v_alerts as
-- 1. سند استلام معتمد لم يُغلف بالكامل بعد أكثر من 3 أيام
select
  'receive_not_packed'::text  as alert_kind,
  'warning'::text             as severity,
  'سند استلام لم يكتمل تغليفه'::text as title_ar,
  format('السند %s: المتبقي %s كجم', p.bond_no, p.remaining_kg)       as body_ar,
  'receive_bond'::text        as ref_type,
  p.bond_id                   as ref_id,
  p.business_date             as ref_date
from v_receive_bond_packaging p
where p.bond_status in ('approved', 'posted')
  and p.remaining_kg > 0
  and p.business_date <= app_business_date() - 3

union all
-- 2. فرق بين الرصيد المخبأ والدفتر (فساد بيانات — يجب أن يظهر دائماً فارغاً)
select
  'balance_drift', 'critical',
  'اختلاف بين الرصيد ودفتر الحركة',
  format('المفتاح %s: الدفتر %s مقابل الرصيد %s', d.stock_key_id, d.ledger_qty, d.cache_qty),
  'stock_key', d.stock_key_id, app_business_date()
from v_stock_balance_drift d

union all
-- 3. قيد مرحّل غير متوازن (لا يفترض حدوثه، لكنه أعلى خطورة مالية)
select
  'unbalanced_entry', 'critical',
  'قيد محاسبي غير متوازن',
  format('القيد %s: %s', e.entry_no, journal_entry_balance_error(e.id)),
  'journal_entry', e.id, e.business_date
from journal_entries e
where e.status = 'posted'
  and journal_entry_balance_error(e.id) is not null;

comment on view v_alerts is
  'بطاقة التنبيهات في لوحة التحكم. كل صف يحمل ref_type/ref_id للنقر.';

-- ── ميزان المراجعة ───────────────────────────────────────────────────────
create or replace view v_trial_balance as
select
  a.id                              as account_id,
  a.code,
  a.name_ar,
  a.account_type,
  coalesce(t.total_debit, 0)        as total_debit,
  coalesce(t.total_credit, 0)       as total_credit,
  coalesce(t.total_debit, 0) - coalesce(t.total_credit, 0) as balance
from accounts a
left join (
  select l.account_id,
         sum(l.base_debit)  as total_debit,
         sum(l.base_credit) as total_credit
  from journal_lines l
  join journal_entries e on e.id = l.entry_id
  where e.status = 'posted'
  group by l.account_id
) t on t.account_id = a.id;

comment on view v_trial_balance is
  'ميزان المراجعة بالعملة الأساسية من القيود المرحّلة فقط.';
