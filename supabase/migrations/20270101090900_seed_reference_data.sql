-- ═══════════════════════════════════════════════════════════════════════════
--  0010 · البيانات المرجعية — Reference data from the Excel workbook
--  Depends on: 0001–0009.
--  Idempotent: safe to re-run (ON CONFLICT DO NOTHING on normalized keys).
-- ═══════════════════════════════════════════════════════════════════════════
--
--  NOTE: this is the *list* sheet only — the dropdown vocabulary. It contains
--  no supplier prices and no movements, so it is safe to keep in Git. The real
--  workbook must never be committed (see .gitignore and ADR-0007).

-- ── الأصناف ───────────────────────────────────────────────────────────────
insert into items (code, name_ar) values
  ('FT',  'تبانة'),
  ('A+',  'سيوف'),
  ('WS',  'ساردين'),
  ('IM',  'باغة'),
  ('CA',  'كمل'),
  ('OC',  'أخطبوط'),
  ('CM',  'طبوب'),
  ('A3',  'ابوعيون'),
  ('T.S', 'باعكيم')
on conflict (code_norm) do nothing;

-- ── الأحجام ───────────────────────────────────────────────────────────────
insert into sizes (code, name_ar, sort_order) values
  ('1_2',      '1 - 2',      10),
  ('2_4',      '2 - 4',      20),
  ('4_6',      '4 - 6',      30),
  ('6_8',      '6 - 8',      40),
  ('10_12',    '10 - 12',    50),
  ('1_up',     '1 وأكبر',    60),
  ('200/300',  '200 - 300',  70),
  ('300/500',  '300 - 500',  80),
  ('500/700',  '500 - 700',  90),
  ('500/1000', '500 - 1000', 100),
  ('700/1000', '700 - 1000', 110)
on conflict (code_norm) do nothing;

-- ── العبوات ───────────────────────────────────────────────────────────────
insert into packages (code, name_ar, net_weight_kg) values
  ('كرتون 10kg', 'كرتون 10 كجم', 10),
  ('كرتون 12kg', 'كرتون 12 كجم', 12),
  ('كرتون 24Kg', 'كرتون 24 كجم', 24),
  ('كيس 10kg',   'كيس 10 كجم',   10),
  ('كيس 12kg',   'كيس 12 كجم',   12),
  ('جونية',      'جونية',        null)
on conflict (code_norm) do nothing;

-- ── دليل الحسابات ─────────────────────────────────────────────────────────
insert into accounts (code, name_ar, account_type, is_postable) values
  ('1',    'الأصول',            'asset',     false),
  ('2',    'الخصوم',            'liability', false),
  ('3',    'حقوق الملكية',      'equity',    false),
  ('4',    'الإيرادات',         'revenue',   false),
  ('5',    'المصروفات',         'expense',   false)
on conflict (code_norm) do nothing;

insert into accounts (code, name_ar, account_type, parent_id, is_postable)
select v.code, v.name_ar, v.account_type::account_type, p.id, true
from (values
  ('1101', 'الصندوق (نقدية)',        'asset',     '1'),
  ('1102', 'البنك',                  'asset',     '1'),
  ('1103', 'المدينون (العملاء)',     'asset',     '1'),
  ('1201', 'المخزون',                'asset',     '1'),
  ('2101', 'الدائنون (الموردون)',    'liability', '2'),
  ('2201', 'مصروفات مستحقة',         'liability', '2'),
  ('3101', 'رأس المال',              'equity',    '3'),
  ('3201', 'الأرباح المحتجزة',       'equity',    '3'),
  ('4101', 'إيرادات المبيعات',       'revenue',   '4'),
  ('5101', 'تكلفة المبيعات',         'expense',   '5'),
  ('5201', 'مصروفات التغليف',        'expense',   '5'),
  ('5301', 'مصروفات الثلج',          'expense',   '5'),
  ('5401', 'مصروفات النقل',          'expense',   '5'),
  ('5501', 'مصروفات العمالة',        'expense',   '5'),
  ('5601', 'مصروفات الكهرباء',       'expense',   '5')
) as v(code, name_ar, account_type, parent_code)
join accounts p on p.code_norm = normalize_code(v.parent_code)
on conflict (code_norm) do nothing;

-- ── ربط العمليات بالحسابات ────────────────────────────────────────────────
insert into account_roles (role_key, account_id)
select v.role_key, a.id
from (values
  ('cash',             '1101'),
  ('bank',             '1102'),
  ('ar',               '1103'),
  ('inventory',        '1201'),
  ('supplier_payable', '2101'),
  ('accrued_expense',  '2201'),
  ('capital',          '3101'),
  ('sales_revenue',    '4101'),
  ('cogs',             '5101'),
  ('packaging_expense','5201'),
  ('ice_expense',      '5301'),
  ('transport_expense','5401'),
  ('labor_expense',    '5501'),
  ('power_expense',    '5601')
) as v(role_key, account_code)
join accounts a on a.code_norm = normalize_code(v.account_code)
on conflict (role_key) do nothing;
