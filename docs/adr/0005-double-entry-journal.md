# ADR-0005 · القيد المزدوج وميزان المراجعة وتكلفة المخزون
# Double-entry journal, deferred balance constraints, weighted-average COGS

- **Status:** Accepted
- **Review item:** #4/#5 — «ربط السندات بالقيود المحاسبية»، «منع قيد غير متوازن»
- **Migrations:** `20270101090300_partners_accounts_fx.sql`, `…090600_journal.sql`, `…090700_posting_rpc.sql`, `…090800_views.sql`

## السياق · Context

كانت الحركات المخزنية تُسجَّل بلا قيود محاسبية مقابلة، فلا يمكن إنتاج ميزان مراجعة أو قائمة دخل أو تكلفة بضاعة مباعة. ولو أضفنا قيوداً بفحص «مجموع المدين = مجموع الدائن» داخل trigger لكل سطر، لاستحال إدراج سطرين بالترتيب (السطر الأول يجعل القيد مكسوراً مؤقتاً).

## القرار · Decision

1. **شجرة حسابات** `accounts` بـ `account_type` و`parent_id` و`is_postable`، وقيد `accounts_check_hierarchy` يمنع تعليق حساب فرعي تحت أب من نوع مختلف. `account_roles` تربط الأدوار المحاسبية (`inventory_raw`, `inventory_packed`, `cogs`, `supplier_payable`, `sales_revenue`…) بحساب فعلي، و`account_for(role_key)` نقطة القراءة الوحيدة في `post_*` — لا تُكتب أرقام حسابات داخل الكود.
2. **قيود مؤجلة عند الالتزام (COMMIT):** `journal_lines_balance` و`journal_entries_balance` هما `constraint trigger ... deferrable initially deferred`، فتُدرج السطور بأي ترتيب ويُتحقق من التوازن عند `commit` فقط. `journal_entry_balance_error(id)` يُنتج رسالة عربية/إنجليزية بالفارق، وتُستخدم أيضاً في `v_alerts`.
3. **قيد السطر الواحد مستحيل:** `journal_lines_one_side check ((debit = 0) <> (credit = 0))` يمنع سطراً صفر/صفر أو صفر/صفرا مزدوجاً، و`assert_journal_balanced` يشترط سطرين على الأقل.
4. **قيد واحد لكل مصدر:** `journal_entries_one_per_source` partial unique index على `(source_type, source_id)` حيث `status <> 'reversed'`؛ قيد العكس يُسجَّل بحالة `reversed` فلا يتعارض مع الأصل.
5. **الجمود:** `journal_immutable_when_posted()` و`journal_lines_immutable()` يمنعان تعديل/حذف قيد مرحَّل لغير الممتازين. `v_trial_balance` لا يعرض إلا `status = 'posted'` ويُجمّع في استعلام فرعي قبل `left join` لتفادي الضرب المتبادل.
6. **تكلفة الوحدة:** `inventory_unit_cost(stock_key_id)` = متوسط مرجّح لأسعار الاستلام المرحَّلة (`sum(qty*price)/sum(qty)`)، وتُستخدم لحساب COGS عند الصرف. **FIFO/دفعات التكلفة** مُؤجَّل كترقية مستقبلية موثّقة: المتوسط المرجّح يطابق سلوك Excel الحالي ويتجنّب تعقيد طبقات التكلفة قبل توفر بيانات تاريخية موثوقة.

## العواقب · Consequences

- **إيجابي:** استحالة إغلاق فترة بقيد مكسور؛ ميزان مراجعة دائماً صفر المجموع؛ كل سند مخزني له أثر محاسبي متطابق وقابل للعكس.
- **تكلفة:** لا يمكن التحقق من توازن القيد داخل معاملة قبل `commit`، لذا اختبارات الرفض تعمل كسكربتات مستقلة في `supabase/tests/expected_failures/` تُشغّلها `scripts/test.sh` وتتحقق من `SQLSTATE`. الواجهة يمكنها التحقق مسبقاً من total المدين/الدائن لإعطاء رسالة فورية، لكن القاعدة هي الحكم النهائي.

## التحقق · Verification

- `01_invariants_test.sql` §5, §8, §11: قيد استلام متوازن `800000.00 = 800000.00`، `v_trial_balance` بمجموع صفر، وعرض `v_alerts` للقيود المكسورة.
- `expected_failures/01_unbalanced_entry.sql` (100/90)، `02_entry_without_lines.sql`، `03_single_line_entry.sql` — الثلاثة تُرفض بـ `23514` عند `commit`.
