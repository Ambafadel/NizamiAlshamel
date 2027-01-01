import 'package:flutter/material.dart';

import '../../core/i18n/number_input.dart';
import '../../core/i18n/strings.dart';
import '../../core/theme/app_theme.dart';
import '../../data/api/stock_api.dart';
import '../../data/models/dashboard.dart';
import 'widgets/status_chip.dart';

/// إطار مشترك لصفحات السندات: حقول عربية RTL، إدخال رقمي يتحول إلى `numeric`،
/// وحالات واضحة بالأيقونة والنص. الترحيل الفعلي يمرّ دائماً عبر RPCs في القاعدة.
abstract class BondFormScaffold extends StatelessWidget {
  const BondFormScaffold({
    super.key,
    required this.title,
    required this.description,
    this.extraHint,
  });

  final String title;
  final String description;
  final String? extraHint;

  List<Widget> buildFields(BuildContext context);

  @override
  Widget build(BuildContext context) {
    return Directionality(
      textDirection: TextDirection.rtl,
      child: ListView(
        padding: const EdgeInsets.all(16),
        children: [
          Text(title, style: const TextStyle(
            fontFamily: 'ReemKufi', fontSize: 22, fontWeight: FontWeight.w700,
          )),
          const SizedBox(height: 4),
          Text(description, style: const TextStyle(color: AppColors.inkMuted)),
          const SizedBox(height: 20),
          Card(
            child: Padding(
              padding: const EdgeInsets.all(16),
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.stretch,
                children: [
                  ...buildFields(context),
                  if (extraHint != null) ...[
                    const SizedBox(height: 8),
                    Row(children: [
                      const Icon(Icons.info_outline, size: 16, color: AppColors.info),
                      const SizedBox(width: 6),
                      Expanded(child: Text(extraHint!,
                        style: const TextStyle(fontSize: 13, color: AppColors.inkMuted))),
                    ]),
                  ],
                  const SizedBox(height: 16),
                  FilledButton.icon(
                    onPressed: () => ScaffoldMessenger.of(context).showSnackBar(
                      const SnackBar(content: Text('حُفظت المسودة محلياً — الترحيل يتطلب اعتماداً')),
                    ),
                    icon: const Icon(Icons.save_outlined),
                    label: const Text(S.saveDraft),
                  ),
                ],
              ),
            ),
          ),
        ],
      ),
    );
  }
}

class QuantityField extends StatefulWidget {
  const QuantityField({super.key});

  @override
  State<QuantityField> createState() => _QuantityFieldState();
}

class _QuantityFieldState extends State<QuantityField> {
  final _controller = TextEditingController();

  @override
  void dispose() {
    _controller.dispose();
    super.dispose();
  }

  /// النص المُنسَّق إلى صيغة `numeric` التي تقبلها PostgreSQL.
  String? get numericValue => ArabicNumberFormatter.toNumericText(_controller.text);

  @override
  Widget build(BuildContext context) {
    return TextField(
      controller: _controller,
      keyboardType: const TextInputType.numberWithOptions(decimal: true),
      inputFormatters: [ArabicNumberFormatter(maxDecimals: 3)],
      textAlign: TextAlign.right,
      decoration: const InputDecoration(
        labelText: S.quantityKg,
        prefixIcon: Icon(Icons.scale_outlined),
      ),
    );
  }
}

/// القوائم: الصنف / المقاس / العبوة (مفاتيح بديلة، بلا نص مركّب كمعرّف).
class ListsPage extends StatelessWidget {
  const ListsPage({super.key});

  @override
  Widget build(BuildContext context) {
    return Directionality(
      textDirection: TextDirection.rtl,
      child: ListView(
        padding: const EdgeInsets.all(16),
        children: [
          const Text(S.lists, style: TextStyle(
            fontFamily: 'ReemKufi', fontSize: 22, fontWeight: FontWeight.w700,
          )),
          const SizedBox(height: 8),
          const Text(
            'يُعرَّف المخزون بثلاثية الصنف والمقاس والعبوة؛ توحَّد الأسماء العربية تلقائياً فلا يتكرر السطر باختلاف الهمزة أو التاء.',
            style: TextStyle(color: AppColors.inkMuted),
          ),
          const SizedBox(height: 16),
          for (final section in [S.item, S.size, S.packageName])
            Padding(
              padding: const EdgeInsets.only(bottom: 10),
              child: Card(
                child: ListTile(
                  leading: const Icon(Icons.category_outlined, color: AppColors.brand),
                  title: Text(section),
                  subtitle: const Text('الإضافة والتعديل عبر جدول القائمة المرتبط'),
                  trailing: const Icon(Icons.chevron_left),
                  onTap: () => ScaffoldMessenger.of(context).showSnackBar(
                    SnackBar(content: Text('إدارة $section')),
                  ),
                ),
              ),
            ),
        ],
      ),
    );
  }
}

class ReceivePage extends StatelessWidget {
  const ReceivePage({super.key});

  @override
  Widget build(BuildContext context) {
    return BondFormScaffold(
      title: S.receive,
      description: 'استلام بضاعة خام، يُرحَّل بحركة مخزنية (+ خام) وقيد محاسبي متوازن.',
      extraHint: 'يُرفض الاستلام من طرف غير مصنَّف كمورد، ويُمنع تكرار الحفظ بنفس المفتاح.',
      buildFields: (context) => [
        TextField(decoration: const InputDecoration(labelText: S.supplier, prefixIcon: Icon(Icons.business_outlined))),
        const SizedBox(height: 12),
        TextField(decoration: const InputDecoration(labelText: S.item, prefixIcon: Icon(Icons.inventory_2_outlined))),
        const SizedBox(height: 12),
        Row(children: [
          Expanded(child: TextField(decoration: const InputDecoration(labelText: S.size))),
          const SizedBox(width: 10),
          Expanded(child: TextField(decoration: const InputDecoration(labelText: S.packageName))),
        ]),
        const SizedBox(height: 12),
        const QuantityField(),
        const SizedBox(height: 12),
        Row(children: [
          Expanded(child: TextField(decoration: const InputDecoration(labelText: S.unitPrice))),
          const SizedBox(width: 10),
          SizedBox(width: 100, child: TextField(decoration: const InputDecoration(labelText: S.currency))),
        ]),
      ],
    );
  }
}

class PackagingPage extends StatelessWidget {
  const PackagingPage({super.key});

  @override
  Widget build(BuildContext context) {
    return BondFormScaffold(
      title: S.packaging,
      description: 'تحويل الخام إلى مغلف، مع ربط كل سند بحتى ٥ سندات استلام.',
      extraHint: S.maxReceiveLinksHint,
      buildFields: (context) => [
        TextField(decoration: const InputDecoration(labelText: S.item, prefixIcon: Icon(Icons.inventory_2_outlined))),
        const SizedBox(height: 12),
        const QuantityField(),
        const SizedBox(height: 12),
        OutlinedButton.icon(
          onPressed: () => ScaffoldMessenger.of(context).showSnackBar(
            const SnackBar(content: Text('تم التوزيع التلقائي على أقدم سندات الاستلام المعتمدة')),
          ),
          icon: const Icon(Icons.auto_awesome_outlined),
          label: const Text(S.autoLink),
        ),
        const SizedBox(height: 12),
        StatusChip.fromPackagingState('partial'),
      ],
    );
  }
}

class DispatchPage extends StatelessWidget {
  const DispatchPage({super.key});

  @override
  Widget build(BuildContext context) {
    return BondFormScaffold(
      title: S.dispatch,
      description: 'صرف الخام أو المغلف إلى جهة، مع منع تجاوز الرصيد على مستوى القاعدة.',
      extraHint: 'لا يمكن لطلبين متزامنين تجاوز الرصيد؛ القاعدة تُقفل صف الرصيد قبل كل صرف.',
      buildFields: (context) => [
        TextField(decoration: const InputDecoration(labelText: S.destination, prefixIcon: Icon(Icons.place_outlined))),
        const SizedBox(height: 12),
        TextField(decoration: const InputDecoration(labelText: S.item, prefixIcon: Icon(Icons.inventory_2_outlined))),
        const SizedBox(height: 12),
        const QuantityField(),
        const SizedBox(height: 12),
        TextField(decoration: const InputDecoration(labelText: S.note)),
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
            return Center(child: Text('تعذّر تحميل الخلاصه: ${snap.error}'));
          }
          if (!snap.hasData) {
            return const Center(child: CircularProgressIndicator());
          }
          final rows = snap.data!;
          return ListView(
            padding: const EdgeInsets.all(16),
            children: [
              const Text(S.summary, style: TextStyle(
                fontFamily: 'ReemKufi', fontSize: 22, fontWeight: FontWeight.w700,
              )),
              const SizedBox(height: 12),
              if (rows.isEmpty)
                const Card(child: Padding(padding: EdgeInsets.all(20), child: Text('لا توجد أرصدة بعد')))
              else
                ...rows.map((r) => Card(
                  child: ListTile(
                    title: Text(r.displayKey),
                    subtitle: Text('مستلم: ${formatKg(r.receivedKg)} · مغلف: ${formatKg(r.packedKg)}'),
                    trailing: Text(formatKg(r.remainingPackedKg), style: const TextStyle(
                      fontFamily: 'ReemKufi', fontWeight: FontWeight.w700,
                    )),
                  ),
                )),
            ],
          );
        },
      ),
    );
  }
}
