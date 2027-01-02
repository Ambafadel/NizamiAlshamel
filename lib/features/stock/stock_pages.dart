import 'package:flutter/material.dart';
import 'package:supabase_flutter/supabase_flutter.dart';

import '../../core/config/env.dart';
import '../../core/i18n/number_input.dart';
import '../../core/i18n/strings.dart';
import '../../core/theme/app_theme.dart';
import '../../data/api/stock_api.dart';
import '../../data/models/catalog.dart';
import '../../data/models/dashboard.dart';
import 'widgets/status_chip.dart';

/// معرّف المنفّذ الممرَّر إلى RPCs الترحيل: في الوضع التجريبي قيمة رمزية،
/// وفي الوضع الحقيقي معرّف مستخدم الجلسة الحالي.
String actorIdOf() {
  if (Env.isDemo) return 'demo';
  return Supabase.instance.client.auth.currentUser?.id ?? '';
}

void _showError(BuildContext context, Object error) {
  final message = error is ApiException ? error.messageAr : '$error';
  ScaffoldMessenger.of(
    context,
  ).showSnackBar(SnackBar(content: Text(message)));
}

void _showOk(BuildContext context, String message) {
  ScaffoldMessenger.of(context).showSnackBar(
    SnackBar(content: Text(message, textDirection: TextDirection.rtl)),
  );
}

/// حقل كمية (كجم) بإدخال رقمي عربي يتحول إلى نص `numeric` صالح للقاعدة.
class QuantityField extends StatelessWidget {
  const QuantityField({super.key, required this.controller, this.label});

  final TextEditingController controller;
  final String? label;

  /// النص المُنسَّق إلى صيغة `numeric` التي تقبلها PostgreSQL.
  String? get numericValue =>
      ArabicNumberFormatter.toNumericText(controller.text);

  @override
  Widget build(BuildContext context) {
    return TextField(
      controller: controller,
      keyboardType: const TextInputType.numberWithOptions(decimal: true),
      inputFormatters: [ArabicNumberFormatter(maxDecimals: 3)],
      textAlign: TextAlign.right,
      decoration: InputDecoration(
        labelText: label ?? S.quantityKg,
        prefixIcon: const Icon(Icons.scale_outlined),
      ),
    );
  }
}

/// حقل اختيار من قائمة مرجعية (صنف/مقاس/عبوة) محمّلة من الخلفية أو المحلي.
/// عند خلوّ القائمة يتحول إلى إدخال يدوي للرمز حتى لا يتعطل العمل.
class _CatalogDropdown extends StatefulWidget {
  const _CatalogDropdown({
    required this.api,
    required this.table,
    required this.label,
    required this.value,
    required this.onChanged,
  });

  final StockApi api;
  final String table;
  final String label;
  final String? value;
  final ValueChanged<String?> onChanged;

  @override
  State<_CatalogDropdown> createState() => _CatalogDropdownState();
}

class _CatalogDropdownState extends State<_CatalogDropdown> {
  late Future<List<ListEntry>> _future;

  @override
  void initState() {
    super.initState();
    _future = widget.api.listEntries(widget.table);
  }

  @override
  Widget build(BuildContext context) {
    return FutureBuilder<List<ListEntry>>(
      future: _future,
      builder: (context, snap) {
        final entries = snap.data ?? const <ListEntry>[];
        if (entries.isEmpty) {
          return TextField(
            textAlign: TextAlign.right,
            decoration: InputDecoration(
              labelText: '${widget.label} — ${S.chooseFromList}',
              prefixIcon: const Icon(Icons.inventory_2_outlined),
            ),
            onChanged: (v) =>
                widget.onChanged(v.trim().isEmpty ? null : v.trim()),
          );
        }
        final validValue = entries.any((e) => e.code == widget.value)
            ? widget.value
            : null;
        return DropdownButtonFormField<String>(
          value: validValue,
          isExpanded: true,
          decoration: InputDecoration(
            labelText: widget.label,
            prefixIcon: const Icon(Icons.inventory_2_outlined),
          ),
          hint: Text(S.chooseFromList),
          items: [
            for (final e in entries)
              DropdownMenuItem<String>(value: e.code, child: Text(e.label)),
          ],
          onChanged: widget.onChanged,
        );
      },
    );
  }
}

/// هيكل نموذج سند: عنوان ووصف وبطاقة حقول وزر حفظ مسودة، ثم قسم السندات
/// الأخيرة أسفل النموذج. الترحيل الفعلي يمرّ دائماً عبر RPCs في القاعدة.
class _BondFormShell extends StatelessWidget {
  const _BondFormShell({
    required this.title,
    required this.description,
    this.extraHint,
    required this.busy,
    required this.onSave,
    required this.children,
    required this.footer,
  });

  final String title;
  final String description;
  final String? extraHint;
  final bool busy;
  final VoidCallback onSave;
  final List<Widget> children;
  final Widget footer;

  @override
  Widget build(BuildContext context) {
    return Directionality(
      textDirection: TextDirection.rtl,
      child: ListView(
        padding: const EdgeInsets.all(16),
        children: [
          Text(
            title,
            style: const TextStyle(
              fontFamily: 'ReemKufi',
              fontSize: 22,
              fontWeight: FontWeight.w700,
            ),
          ),
          const SizedBox(height: 4),
          Text(description, style: const TextStyle(color: AppColors.inkMuted)),
          const SizedBox(height: 20),
          Card(
            child: Padding(
              padding: const EdgeInsets.all(16),
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.stretch,
                children: [
                  ...children,
                  if (extraHint != null) ...[
                    const SizedBox(height: 8),
                    Row(
                      children: [
                        const Icon(
                          Icons.info_outline,
                          size: 16,
                          color: AppColors.info,
                        ),
                        const SizedBox(width: 6),
                        Expanded(
                          child: Text(
                            extraHint!,
                            style: const TextStyle(
                              fontSize: 13,
                              color: AppColors.inkMuted,
                            ),
                          ),
                        ),
                      ],
                    ),
                  ],
                  const SizedBox(height: 16),
                  FilledButton.icon(
                    onPressed: busy ? null : onSave,
                    icon: busy
                        ? const SizedBox(
                            width: 18,
                            height: 18,
                            child: CircularProgressIndicator(strokeWidth: 2),
                          )
                        : const Icon(Icons.save_outlined),
                    label: Text(busy ? 'جاري الحفظ…' : S.saveDraft),
                  ),
                ],
              ),
            ),
          ),
          const SizedBox(height: 16),
          footer,
        ],
      ),
    );
  }
}

/// قائمة السندات الأخيرة من نوعٍ واحد مع أزرار الترحيل (وللتغليف:
/// الربط التلقائي بالاستلامات). تُعاد قراءتها عبر [refreshToken].
class _RecentBonds extends StatefulWidget {
  const _RecentBonds({
    required this.api,
    required this.kind,
    required this.refreshToken,
  });

  final StockApi api;
  final String kind;
  final int refreshToken;

  @override
  State<_RecentBonds> createState() => _RecentBondsState();
}

class _RecentBondsState extends State<_RecentBonds> {
  late Future<List<BondDraft>> _future;
  String? _busyId;

  @override
  void initState() {
    super.initState();
    _reload();
  }

  @override
  void didUpdateWidget(_RecentBonds oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (oldWidget.refreshToken != widget.refreshToken) _reload();
  }

  void _reload() {
    _future = widget.api.recentBonds(widget.kind);
  }

  Future<void> _post(BondDraft bond) async {
    setState(() => _busyId = bond.id);
    try {
      final actor = actorIdOf();
      switch (bond.kind) {
        case 'receive':
          await widget.api.postReceiveBond(bond.id, actor);
        case 'packaging':
          await widget.api.postPackagingBond(bond.id, actor);
        case 'dispatch':
          await widget.api.postDispatchBond(bond.id, actor);
      }
      if (mounted) {
        _showOk(context, S.bondPosted);
        setState(_reload);
      }
    } catch (e) {
      if (mounted) _showError(context, e);
    } finally {
      if (mounted) setState(() => _busyId = null);
    }
  }

  Future<void> _autoLink(BondDraft bond) async {
    setState(() => _busyId = bond.id);
    try {
      final count = await widget.api.autoLinkPackagingBond(
        bond.id,
        actorIdOf(),
      );
      if (mounted) {
        _showOk(context, '$S.linkedOk — $count رابط');
        setState(_reload);
      }
    } catch (e) {
      if (mounted) _showError(context, e);
    } finally {
      if (mounted) setState(() => _busyId = null);
    }
  }

  @override
  Widget build(BuildContext context) {
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        const Row(
          children: [
            Icon(Icons.receipt_long_outlined, color: AppColors.brand),
            SizedBox(width: 8),
            Text(
              S.recentBonds,
              style: TextStyle(
                fontFamily: 'ReemKufi',
                fontSize: 17,
                fontWeight: FontWeight.w700,
              ),
            ),
          ],
        ),
        const SizedBox(height: 10),
        FutureBuilder<List<BondDraft>>(
          future: _future,
          builder: (context, snap) {
            if (snap.hasError) {
              return Card(
                child: Padding(
                  padding: const EdgeInsets.all(16),
                  child: Text('تعذّر تحميل السندات: ${snap.error}'),
                ),
              );
            }
            if (!snap.hasData) {
              return const Center(child: CircularProgressIndicator());
            }
            final bonds = snap.data!;
            if (bonds.isEmpty) {
              return const Card(
                child: Padding(
                  padding: EdgeInsets.all(16),
                  child: Text(S.noBonds),
                ),
              );
            }
            return Column(
              children: [
                for (final bond in bonds)
                  Padding(
                    padding: const EdgeInsets.only(bottom: 10),
                    child: Card(
                      child: Padding(
                        padding: const EdgeInsets.all(14),
                        child: Column(
                          crossAxisAlignment: CrossAxisAlignment.start,
                          children: [
                            Row(
                              children: [
                                Expanded(
                                  child: Text(
                                    bond.bondNo.isEmpty
                                        ? bond.id
                                        : bond.bondNo,
                                    style: const TextStyle(
                                      fontFamily: 'ReemKufi',
                                      fontWeight: FontWeight.w700,
                                    ),
                                  ),
                                ),
                                StatusChip.fromBondStatus(bond.status),
                              ],
                            ),
                            const SizedBox(height: 6),
                            Text(
                              bond.title.replaceAll('|', ' · '),
                              style: const TextStyle(color: AppColors.inkMuted),
                            ),
                            const SizedBox(height: 2),
                            Text(
                              '${formatKg(bond.qtyKg)}'
                              '${bond.counterparty.isEmpty ? '' : ' · ${bond.counterparty}'}',
                            ),
                            if (bond.isDraft) ...[
                              const SizedBox(height: 10),
                              Row(
                                children: [
                                  Expanded(
                                    child: FilledButton.icon(
                                      onPressed: _busyId == bond.id
                                          ? null
                                          : () => _post(bond),
                                      icon: const Icon(Icons.check_circle_outline),
                                      label: const Text(S.post),
                                    ),
                                  ),
                                  if (bond.kind == 'packaging') ...[
                                    const SizedBox(width: 10),
                                    Expanded(
                                      child: OutlinedButton.icon(
                                        onPressed: _busyId == bond.id
                                            ? null
                                            : () => _autoLink(bond),
                                        icon: const Icon(
                                          Icons.auto_awesome_outlined,
                                        ),
                                        label: const Text(S.autoLink),
                                      ),
                                    ),
                                  ],
                                ],
                              ),
                            ],
                          ],
                        ),
                      ),
                    ),
                  ),
              ],
            );
          },
        ),
      ],
    );
  }
}

/// يتحقق من الكمية المحوّلة ويعيد نصها الرقمي، أو يرمي/يعرض خطأً واضحاً.
String? _validQty(BuildContext context, TextEditingController controller) {
  final text = ArabicNumberFormatter.toNumericText(controller.text);
  final value = text == null ? null : num.tryParse(text);
  if (value == null || value <= 0) {
    _showError(context, const ApiException('أدخل كمية صحيحة أكبر من صفر'));
    return null;
  }
  return text;
}

/// القوائم: الصنف / المقاس / العبوة (مفاتيح بديلة، بلا نص مركّب كمعرّف)،
/// مع إضافة أسماء جديدة من الواجهة نفسها.
class ListsPage extends StatelessWidget {
  const ListsPage({super.key, required this.api});

  final StockApi api;

  @override
  Widget build(BuildContext context) {
    return Directionality(
      textDirection: TextDirection.rtl,
      child: ListView(
        padding: const EdgeInsets.all(16),
        children: [
          const Text(
            S.lists,
            style: TextStyle(
              fontFamily: 'ReemKufi',
              fontSize: 22,
              fontWeight: FontWeight.w700,
            ),
          ),
          const SizedBox(height: 8),
          const Text(
            'يُعرَّف المخزون بثلاثية الصنف والمقاس والعبوة؛ توحَّد الأسماء العربية تلقائياً فلا يتكرر السطر باختلاف الهمزة أو التاء.',
            style: TextStyle(color: AppColors.inkMuted),
          ),
          const SizedBox(height: 16),
          _ListSection(api: api, table: 'items', title: S.item),
          _ListSection(api: api, table: 'sizes', title: S.size),
          _ListSection(api: api, table: 'packages', title: S.packageName),
        ],
      ),
    );
  }
}

class _ListSection extends StatefulWidget {
  const _ListSection({
    required this.api,
    required this.table,
    required this.title,
  });

  final StockApi api;
  final String table;
  final String title;

  @override
  State<_ListSection> createState() => _ListSectionState();
}

class _ListSectionState extends State<_ListSection> {
  late Future<List<ListEntry>> _future;

  @override
  void initState() {
    super.initState();
    _future = widget.api.listEntries(widget.table);
  }

  Future<void> _addEntry() async {
    final codeController = TextEditingController();
    final nameController = TextEditingController();
    final confirmed = await showDialog<bool>(
      context: context,
      builder: (dialogContext) => AlertDialog(
        title: Text('إضافة ${widget.title}'),
        content: Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            TextField(
              controller: codeController,
              textAlign: TextAlign.right,
              decoration: const InputDecoration(
                labelText: S.code,
                hintText: 'مثال: FT',
              ),
            ),
            const SizedBox(height: 12),
            TextField(
              controller: nameController,
              textAlign: TextAlign.right,
              decoration: const InputDecoration(labelText: S.nameAr),
            ),
          ],
        ),
        actions: [
          TextButton(
            onPressed: () => Navigator.pop(dialogContext, false),
            child: const Text('إلغاء'),
          ),
          FilledButton(
            onPressed: () => Navigator.pop(dialogContext, true),
            child: const Text(S.addEntry),
          ),
        ],
      ),
    );
    if (confirmed != true || !mounted) return;
    final code = codeController.text.trim();
    final name = nameController.text.trim();
    if (code.isEmpty || name.isEmpty) {
      _showError(context, const ApiException('أدخل الرمز والاسم العربي معاً'));
      return;
    }
    try {
      await widget.api.addListEntry(widget.table, code, name);
      if (mounted) {
        _showOk(context, 'أُضيف «$name» إلى القائمة');
        setState(() => _future = widget.api.listEntries(widget.table));
      }
    } catch (e) {
      if (mounted) _showError(context, e);
    }
  }

  @override
  Widget build(BuildContext context) {
    return Padding(
      padding: const EdgeInsets.only(bottom: 14),
      child: Card(
        child: Padding(
          padding: const EdgeInsets.all(14),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              Row(
                children: [
                  const Icon(Icons.category_outlined, color: AppColors.brand),
                  const SizedBox(width: 8),
                  Expanded(
                    child: Text(
                      widget.title,
                      style: const TextStyle(
                        fontFamily: 'ReemKufi',
                        fontSize: 16,
                        fontWeight: FontWeight.w700,
                      ),
                    ),
                  ),
                  FilledButton.icon(
                    onPressed: _addEntry,
                    icon: const Icon(Icons.add),
                    label: const Text(S.addEntry),
                    style: FilledButton.styleFrom(
                      minimumSize: const Size(0, 40),
                    ),
                  ),
                ],
              ),
              const SizedBox(height: 8),
              FutureBuilder<List<ListEntry>>(
                future: _future,
                builder: (context, snap) {
                  if (snap.hasError) {
                    return Text('تعذّر تحميل القائمة: ${snap.error}');
                  }
                  if (!snap.hasData) {
                    return const Center(child: CircularProgressIndicator());
                  }
                  final entries = snap.data!;
                  if (entries.isEmpty) {
                    return const Text(
                      'القائمة فارغة — أضف أول سطر',
                      style: TextStyle(color: AppColors.inkMuted),
                    );
                  }
                  return Column(
                    children: [
                      for (final e in entries)
                        ListTile(
                          dense: true,
                          contentPadding: EdgeInsets.zero,
                          leading: Chip(label: Text(e.code)),
                          title: Text(e.nameAr),
                        ),
                    ],
                  );
                },
              ),
            ],
          ),
        ),
      ),
    );
  }
}

class ReceivePage extends StatefulWidget {
  const ReceivePage({super.key, required this.api});

  final StockApi api;

  @override
  State<ReceivePage> createState() => _ReceivePageState();
}

class _ReceivePageState extends State<ReceivePage> {
  final _supplier = TextEditingController();
  final _qty = TextEditingController();
  final _price = TextEditingController();
  final _currency = TextEditingController(text: 'YER');
  final _notes = TextEditingController();
  String? _itemCode;
  String? _sizeCode;
  String? _packageCode;
  bool _busy = false;
  int _recentToken = 0;

  @override
  void dispose() {
    _supplier.dispose();
    _qty.dispose();
    _price.dispose();
    _currency.dispose();
    _notes.dispose();
    super.dispose();
  }

  Future<void> _save() async {
    if (_supplier.text.trim().isEmpty) {
      _showError(context, const ApiException('أدخل اسم المورد'));
      return;
    }
    if (_itemCode == null || _sizeCode == null || _packageCode == null) {
      _showError(
        context,
        const ApiException('اختر الصنف والمقاس والعبوة من القوائم'),
      );
      return;
    }
    final qtyText = _validQty(context, _qty);
    if (qtyText == null) return;
    final priceText =
        ArabicNumberFormatter.toNumericText(_price.text) ?? '0';
    setState(() => _busy = true);
    try {
      final id = await widget.api.createReceiveBond(
        supplierName: _supplier.text.trim(),
        itemCode: _itemCode!,
        sizeCode: _sizeCode!,
        packageCode: _packageCode!,
        qtyKg: qtyText,
        unitPrice: priceText,
        currency: _currency.text.trim().isEmpty
            ? 'YER'
            : _currency.text.trim(),
        notes: _notes.text.trim(),
      );
      if (!mounted) return;
      _showOk(context, '${S.bondSaved}: $id');
      _supplier.clear();
      _qty.clear();
      _price.clear();
      _notes.clear();
      setState(() => _recentToken++);
    } catch (e) {
      if (mounted) _showError(context, e);
    } finally {
      if (mounted) setState(() => _busy = false);
    }
  }

  @override
  Widget build(BuildContext context) {
    return _BondFormShell(
      title: S.receive,
      description:
          'استلام بضاعة خام، يُرحَّل بحركة مخزنية (+ خام) وقيد محاسبي متوازن.',
      extraHint:
          'يُرفض الاستلام من طرف غير مصنَّف كمورد، ويُمنع تكرار الحفظ بنفس المفتاح.',
      busy: _busy,
      onSave: _save,
      footer: _RecentBonds(
        api: widget.api,
        kind: 'receive',
        refreshToken: _recentToken,
      ),
      children: [
        TextField(
          controller: _supplier,
          textAlign: TextAlign.right,
          decoration: const InputDecoration(
            labelText: S.supplier,
            prefixIcon: Icon(Icons.business_outlined),
          ),
        ),
        const SizedBox(height: 12),
        _CatalogDropdown(
          api: widget.api,
          table: 'items',
          label: S.item,
          value: _itemCode,
          onChanged: (v) => setState(() => _itemCode = v),
        ),
        const SizedBox(height: 12),
        Row(
          children: [
            Expanded(
              child: _CatalogDropdown(
                api: widget.api,
                table: 'sizes',
                label: S.size,
                value: _sizeCode,
                onChanged: (v) => setState(() => _sizeCode = v),
              ),
            ),
            const SizedBox(width: 10),
            Expanded(
              child: _CatalogDropdown(
                api: widget.api,
                table: 'packages',
                label: S.packageName,
                value: _packageCode,
                onChanged: (v) => setState(() => _packageCode = v),
              ),
            ),
          ],
        ),
        const SizedBox(height: 12),
        QuantityField(controller: _qty),
        const SizedBox(height: 12),
        Row(
          children: [
            Expanded(
              child: TextField(
                controller: _price,
                keyboardType: const TextInputType.numberWithOptions(
                  decimal: true,
                ),
                inputFormatters: [ArabicNumberFormatter(maxDecimals: 2)],
                textAlign: TextAlign.right,
                decoration: const InputDecoration(labelText: S.unitPrice),
              ),
            ),
            const SizedBox(width: 10),
            SizedBox(
              width: 110,
              child: TextField(
                controller: _currency,
                textAlign: TextAlign.center,
                decoration: const InputDecoration(labelText: S.currency),
              ),
            ),
          ],
        ),
        const SizedBox(height: 12),
        TextField(
          controller: _notes,
          textAlign: TextAlign.right,
          decoration: const InputDecoration(labelText: S.note),
        ),
      ],
    );
  }
}

class PackagingPage extends StatefulWidget {
  const PackagingPage({super.key, required this.api});

  final StockApi api;

  @override
  State<PackagingPage> createState() => _PackagingPageState();
}

class _PackagingPageState extends State<PackagingPage> {
  final _qty = TextEditingController();
  final _notes = TextEditingController();
  String? _itemCode;
  String? _sizeCode;
  String? _packageCode;
  bool _busy = false;
  int _recentToken = 0;

  @override
  void dispose() {
    _qty.dispose();
    _notes.dispose();
    super.dispose();
  }

  Future<void> _save() async {
    if (_itemCode == null || _sizeCode == null || _packageCode == null) {
      _showError(
        context,
        const ApiException('اختر الصنف والمقاس والعبوة من القوائم'),
      );
      return;
    }
    final qtyText = _validQty(context, _qty);
    if (qtyText == null) return;
    setState(() => _busy = true);
    try {
      final id = await widget.api.createPackagingBond(
        itemCode: _itemCode!,
        sizeCode: _sizeCode!,
        packageCode: _packageCode!,
        qtyKg: qtyText,
        notes: _notes.text.trim(),
      );
      if (!mounted) return;
      _showOk(context, '${S.bondSaved}: $id');
      _qty.clear();
      _notes.clear();
      setState(() => _recentToken++);
    } catch (e) {
      if (mounted) _showError(context, e);
    } finally {
      if (mounted) setState(() => _busy = false);
    }
  }

  @override
  Widget build(BuildContext context) {
    return _BondFormShell(
      title: S.packaging,
      description: 'تحويل الخام إلى مغلف، مع ربط كل سند بحتى ٥ سندات استلام.',
      extraHint: S.maxReceiveLinksHint,
      busy: _busy,
      onSave: _save,
      footer: _RecentBonds(
        api: widget.api,
        kind: 'packaging',
        refreshToken: _recentToken,
      ),
      children: [
        _CatalogDropdown(
          api: widget.api,
          table: 'items',
          label: S.item,
          value: _itemCode,
          onChanged: (v) => setState(() => _itemCode = v),
        ),
        const SizedBox(height: 12),
        Row(
          children: [
            Expanded(
              child: _CatalogDropdown(
                api: widget.api,
                table: 'sizes',
                label: S.size,
                value: _sizeCode,
                onChanged: (v) => setState(() => _sizeCode = v),
              ),
            ),
            const SizedBox(width: 10),
            Expanded(
              child: _CatalogDropdown(
                api: widget.api,
                table: 'packages',
                label: S.packageName,
                value: _packageCode,
                onChanged: (v) => setState(() => _packageCode = v),
              ),
            ),
          ],
        ),
        const SizedBox(height: 12),
        QuantityField(controller: _qty),
        const SizedBox(height: 12),
        TextField(
          controller: _notes,
          textAlign: TextAlign.right,
          decoration: const InputDecoration(labelText: S.note),
        ),
        const SizedBox(height: 12),
        const Align(
          alignment: Alignment.centerRight,
          child: StatusChip.fromPackagingState('partial'),
        ),
      ],
    );
  }
}

class DispatchPage extends StatefulWidget {
  const DispatchPage({super.key, required this.api});

  final StockApi api;

  @override
  State<DispatchPage> createState() => _DispatchPageState();
}

class _DispatchPageState extends State<DispatchPage> {
  final _destination = TextEditingController();
  final _qty = TextEditingController();
  final _notes = TextEditingController();
  String? _itemCode;
  String? _sizeCode;
  String? _packageCode;
  bool _toCustomer = true;
  bool _busy = false;
  int _recentToken = 0;

  @override
  void dispose() {
    _destination.dispose();
    _qty.dispose();
    _notes.dispose();
    super.dispose();
  }

  Future<void> _save() async {
    if (_destination.text.trim().isEmpty) {
      _showError(context, const ApiException('أدخل جهة الصرف'));
      return;
    }
    if (_itemCode == null || _sizeCode == null || _packageCode == null) {
      _showError(
        context,
        const ApiException('اختر الصنف والمقاس والعبوة من القوائم'),
      );
      return;
    }
    final qtyText = _validQty(context, _qty);
    if (qtyText == null) return;
    setState(() => _busy = true);
    try {
      final id = await widget.api.createDispatchBond(
        destinationName: _destination.text.trim(),
        toCustomer: _toCustomer,
        itemCode: _itemCode!,
        sizeCode: _sizeCode!,
        packageCode: _packageCode!,
        qtyKg: qtyText,
        notes: _notes.text.trim(),
      );
      if (!mounted) return;
      _showOk(context, '${S.bondSaved}: $id');
      _destination.clear();
      _qty.clear();
      _notes.clear();
      setState(() => _recentToken++);
    } catch (e) {
      if (mounted) _showError(context, e);
    } finally {
      if (mounted) setState(() => _busy = false);
    }
  }

  @override
  Widget build(BuildContext context) {
    return _BondFormShell(
      title: S.dispatch,
      description:
          'صرف الخام أو المغلف إلى جهة، مع منع تجاوز الرصيد على مستوى القاعدة.',
      extraHint:
          'لا يمكن لطلبين متزامنين تجاوز الرصيد؛ القاعدة تُقفل صف الرصيد قبل كل صرف.',
      busy: _busy,
      onSave: _save,
      footer: _RecentBonds(
        api: widget.api,
        kind: 'dispatch',
        refreshToken: _recentToken,
      ),
      children: [
        SegmentedButton<bool>(
          segments: const [
            ButtonSegment<bool>(
              value: true,
              icon: Icon(Icons.person_outline),
              label: Text(S.customer),
            ),
            ButtonSegment<bool>(
              value: false,
              icon: Icon(Icons.public_outlined),
              label: Text(S.destinationKind),
            ),
          ],
          selected: {_toCustomer},
          onSelectionChanged: (selection) =>
              setState(() => _toCustomer = selection.first),
        ),
        const SizedBox(height: 12),
        TextField(
          controller: _destination,
          textAlign: TextAlign.right,
          decoration: const InputDecoration(
            labelText: S.destination,
            prefixIcon: Icon(Icons.place_outlined),
          ),
        ),
        const SizedBox(height: 12),
        _CatalogDropdown(
          api: widget.api,
          table: 'items',
          label: S.item,
          value: _itemCode,
          onChanged: (v) => setState(() => _itemCode = v),
        ),
        const SizedBox(height: 12),
        Row(
          children: [
            Expanded(
              child: _CatalogDropdown(
                api: widget.api,
                table: 'sizes',
                label: S.size,
                value: _sizeCode,
                onChanged: (v) => setState(() => _sizeCode = v),
              ),
            ),
            const SizedBox(width: 10),
            Expanded(
              child: _CatalogDropdown(
                api: widget.api,
                table: 'packages',
                label: S.packageName,
                value: _packageCode,
                onChanged: (v) => setState(() => _packageCode = v),
              ),
            ),
          ],
        ),
        const SizedBox(height: 12),
        QuantityField(controller: _qty),
        const SizedBox(height: 12),
        TextField(
          controller: _notes,
          textAlign: TextAlign.right,
          decoration: const InputDecoration(labelText: S.note),
        ),
      ],
    );
  }
}

class SummaryPage extends StatefulWidget {
  const SummaryPage({super.key, required this.api});

  final StockApi api;

  @override
  State<SummaryPage> createState() => _SummaryPageState();
}

class _SummaryPageState extends State<SummaryPage> {
  late Future<List<StockSummaryRow>> _future;

  @override
  void initState() {
    super.initState();
    _reload();
  }

  void _reload() {
    _future = widget.api.stockSummary();
  }

  @override
  Widget build(BuildContext context) {
    return Directionality(
      textDirection: TextDirection.rtl,
      child: FutureBuilder<List<StockSummaryRow>>(
        future: _future,
        builder: (context, snap) {
          if (snap.hasError) {
            return Center(
              child: Padding(
                padding: const EdgeInsets.all(24),
                child: Column(
                  mainAxisSize: MainAxisSize.min,
                  children: [
                    Text(
                      'تعذّر تحميل الخلاصه: ${snap.error}',
                      textAlign: TextAlign.center,
                    ),
                    const SizedBox(height: 12),
                    FilledButton(
                      onPressed: () => setState(_reload),
                      child: const Text('إعادة المحاولة'),
                    ),
                  ],
                ),
              ),
            );
          }
          if (!snap.hasData) {
            return const Center(child: CircularProgressIndicator());
          }
          final rows = snap.data!;
          return RefreshIndicator(
            onRefresh: () async {
              setState(_reload);
              await _future;
            },
            child: ListView(
              padding: const EdgeInsets.all(16),
              children: [
                const Text(
                  S.summary,
                  style: TextStyle(
                    fontFamily: 'ReemKufi',
                    fontSize: 22,
                    fontWeight: FontWeight.w700,
                  ),
                ),
                const SizedBox(height: 12),
                if (rows.isEmpty)
                  const Card(
                    child: Padding(
                      padding: EdgeInsets.all(20),
                      child: Text('لا توجد أرصدة بعد'),
                    ),
                  )
                else
                  ...rows.map(
                    (r) => Card(
                      child: ListTile(
                        title: Text(r.displayKey),
                        subtitle: Text(
                          'مستلم: ${formatKg(r.receivedKg)} · '
                          'مغلف: ${formatKg(r.packedKg)} · '
                          'مصروف: ${formatKg(r.dispatchedPackedKg + r.dispatchedRawKg)} · '
                          'متبقي خام: ${formatKg(r.remainingRawKg)}',
                        ),
                        trailing: Text(
                          formatKg(r.remainingPackedKg),
                          style: const TextStyle(
                            fontFamily: 'ReemKufi',
                            fontWeight: FontWeight.w700,
                          ),
                        ),
                      ),
                    ),
                  ),
              ],
            ),
          );
        },
      ),
    );
  }
}
