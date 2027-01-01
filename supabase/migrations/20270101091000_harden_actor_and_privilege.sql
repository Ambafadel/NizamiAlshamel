-- ═══════════════════════════════════════════════════════════════════════════
--  0010 · إحكام هوية المنفذ وصلاحيات التجاوز — Harden actor & privilege GUCs
--  Depends on: 0001 … 0009.
--
--  لماذا هذه الترحيلة؟
--  `app_privileged()` كان يقبل `app.privileged = on`، و`stock_balances_guard()`
--  كانت تثق بـ `app.stock_balance_owner = ledger` وحده. لكن `set_config` متاح
--  للعموم (ويحتاجه PostgREST)، فيستطيع أي عميل مصادَّق تزوير هذين المتغيرين
--  عبر RPC وتجاوز جمود السندات وحارس الرصيد.
--
--  الإصلاح على طبقتين:
--  1) `app_privileged()` محصور في أدوار قاعدة البيانات المرفوعة، لا في GUC؛
--  2) كاتب الكاش `apply_stock_movement()` يصبح SECURITY DEFINER، وحارس
--     الكاش يشترط `app_privileged()` إضافةً إلى علامة الكاتب. فيصبح تزوير
--     `app.stock_balance_owner` بلا أثر لأن دور العميل لا يجتاز الشرط الأول.
-- ═══════════════════════════════════════════════════════════════════════════

-- المنفذ: يُؤخذ من الجلسة الموثوقة، وإلا من JWT claim الذي يضعه PostgREST.
create or replace function app_actor() returns uuid
language sql stable as $$
  select coalesce(
    nullif(current_setting('app.actor_id', true), ''),
    nullif(current_setting('request.jwt.claim.sub', true), '')
  )::uuid;
$$;

-- صلاحية التجاوز محصورة في أدوار قاعدة البيانات المرفوعة فقط، لا في GUC.
create or replace function app_privileged() returns boolean
language sql stable as $$
  select current_user in ('postgres', 'service_role', 'supabase_admin');
$$;

comment on function app_privileged() is
  'True for elevated database roles only; client-settable GUCs are never trusted.';

-- كاتب الكاش الوحيد يعمل بصلاحية المالك (SECURITY DEFINER) ليتمكن من ضبط
-- علامة `app.stock_balance_owner` والكتابة في stock_balances تحت أي دور استدعاء.
alter function apply_stock_movement() security definer set search_path = public, pg_temp;
alter function rebuild_stock_balances() security definer set search_path = public, pg_temp;

-- الحارس: لا يكفي تزوير علامة الكاتب، بل يجب أن يكون المنفذ دوراً مرفوعاً.
create or replace function stock_balances_guard() returns trigger
language plpgsql
set search_path = public, pg_temp
as $$
begin
  if not app_privileged()
     or coalesce(current_setting('app.stock_balance_owner', true), '') <> 'ledger' then
    raise exception
      'لا يمكن تعديل الرصيد مباشرة؛ استخدم حركة مخزنية / '
      'stock_balances may only be written by the ledger trigger'
      using errcode = '42501';
  end if;
  return coalesce(new, old);
end;
$$;
