# ADR-0008 · إحكام هوية المنفذ وإزالة تجاوز الصلاحيات القابل للتزوير
# Unforgeable actor context and privilege checks

- **Status:** Accepted
- **Review item:** ثغرة اكتُشفت أثناء ربط تطبيق Flutter بـ Supabase (#5/#15)
- **Migration:** `20270101091000_harden_actor_and_privilege.sql`

## السياق · Context

اعتمدت الترحيلات الأولى على متغيرات جلسة مخصّصة: `app.actor_id` للمنفذ، `app.stock_balance_owner = ledger` لكاتب الكاش، و`app.privileged = on` للسماح بتعديل السندات المرحّلة. لكن `pg_catalog.set_config()` متاح للعموم (ويحتاجه PostgREST)، فأي عميل مصادَّق يستطيع استدعاءه عبر RPC وتزوير `app.privileged` أو `app.stock_balance_owner`، فيتجاوز جمود السندات وحارس الرصيد. كما أن استدعاء `set_config` في طلب PostgREST منفصل لا يضمن بقاء القيمة للطلب التالي بسبب تجمع الاتصالات.

## القرار · Decision

1. `app_actor()` يقرأ `app.actor_id` (من جلسة الخادم الموثوقة) وإلا `request.jwt.claim.sub` الذي يضعه PostgREST من JWT، فيُمرَّر `p_actor` صراحةً إلى كل RPC من التطبيق.
2. `app_privileged()` يُحصَر في أدوار قاعدة البيانات المرفوعة فقط (`postgres`, `service_role`, `supabase_admin`)؛ أي GUC لا يمنح صلاحية تجاوز.
3. `apply_stock_movement()` و`rebuild_stock_balances()` يصبحان `SECURITY DEFINER` مع `search_path` ثابت، ليتمكنا من الكتابة في `stock_balances` تحت أي دور استدعاء.
4. `stock_balances_guard()` يشترط `app_privileged()` **و** `app.stock_balance_owner = ledger` معاً، فيصبح تزوير العلامة بلا أثر.

## العواقب · Consequences

- **إيجابي:** إغلاق ثغرتَي تجاوز الجمود وتجاوز حارس الرصيد دون تعطيل المسارات الشرعية؛ توافق كامل مع نموذج JWT في Supabase.
- **تكلفة:** لا يمكن لدور تطبيق عادي تعديل سند مرحّل أو الكاش بأي وسيلة، حتى بصلاحية `UPDATE` على الجدول؛ التصحيح يمرّ حصراً عبر `reverse_voucher()` و`rebuild_stock_balances()` بصلاحية مرفوعة.

## التحقق · Verification

`01_invariants_test.sql` §13: مع دور `app_client`، تزوير `app.stock_balance_owner` و`app.privileged` معاً ما زال يُرفض بـ `42501` عند محاولة تعديل الكاش أو تعديل سند مرحّل؛ و`app_actor()` يعود إلى JWT claim عند غياب `app.actor_id`.
