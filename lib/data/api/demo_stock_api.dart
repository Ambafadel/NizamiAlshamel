import 'dart:convert';

import 'package:shared_preferences/shared_preferences.dart';

import '../../core/i18n/number_input.dart';
import '../models/catalog.dart';
import '../models/dashboard.dart';
import 'stock_api.dart';

/// تنفيذ محلي كامل لعقد [StockApi] يعمل دون أي خادم (الوضع التجريبي).
///
/// يحاكي قواعد العمل الأساسية في القاعدة: الاستلام يزيد الخام، التغليف
/// يحوّل الخام إلى مغلف، الصرف يُرفض عند تجاوز الرصيد المتاح، ولا يُرحَّل
/// السند مرتين. البيانات تُحفظ في التخزين المحلي للجهاز فتبقى المسودات
/// والأرصدة التجريبية بعد إغلاق التطبيق وإعادة فتحه.
///
/// القيم الرقمية تبقى `num` من نص الإدخال العربي مباشرة — لا `double`
/// في مسار الحساب — حفاظاً على دقة numeric(18,3) في القاعدة الحقيقية.
class DemoStockApi implements StockApi {
  DemoStockApi();

  static const _storageKey = 'nizam_demo_v2';

  bool _loaded = false;
  // قوائم البذرة const في المصدر (غير قابلة للإضافة)؛ ننسخها هنا لتكون
  // قابلة للنمو عند إضافة أسماء جديدة من شاشة القوائم.
  final Map<String, List<ListEntry>> _lists = {
    'items': List<ListEntry>.of(_seedItems()),
    'sizes': List<ListEntry>.of(_seedSizes()),
    'packages': List<ListEntry>.of(_seedPackages()),
  };
  final List<BondDraft> _bonds = [];
  final Map<String, _DemoStock> _stock = {};
  num _receivedToday = 0;
  num _receivedMonth = 0;
  num _packedToday = 0;
  num _packedMonth = 0;
  num _dispatchedToday = 0;
  num _dispatchedMonth = 0;
  int _counter = 0;

  static List<ListEntry> _seedItems() => const [
        ListEntry(id: 'item-FT', code: 'FT', nameAr: 'تبانة'),
        ListEntry(id: 'item-A+', code: 'A+', nameAr: 'سيوف'),
        ListEntry(id: 'item-WS', code: 'WS', nameAr: 'ساردين'),
        ListEntry(id: 'item-IM', code: 'IM', nameAr: 'باغة'),
        ListEntry(id: 'item-CA', code: 'CA', nameAr: 'كمل'),
        ListEntry(id: 'item-OC', code: 'OC', nameAr: 'أخطبوط'),
        ListEntry(id: 'item-CM', code: 'CM', nameAr: 'طبوب'),
        ListEntry(id: 'item-A3', code: 'A3', nameAr: 'ابوعيون'),
        ListEntry(id: 'item-TS', code: 'T.S', nameAr: 'باعكيم'),
      ];

  static List<ListEntry> _seedSizes() => const [
        ListEntry(id: 'size-1_2', code: '1_2', nameAr: '1 - 2'),
        ListEntry(id: 'size-2_4', code: '2_4', nameAr: '2 - 4'),
        ListEntry(id: 'size-4_6', code: '4_6', nameAr: '4 - 6'),
        ListEntry(id: 'size-6_8', code: '6_8', nameAr: '6 - 8'),
        ListEntry(id: 'size-10_12', code: '10_12', nameAr: '10 - 12'),
        ListEntry(id: 'size-1up', code: '1_up', nameAr: '1 وأكبر'),
        ListEntry(id: 'size-200_300', code: '200/300', nameAr: '200 - 300'),
        ListEntry(id: 'size-300_500', code: '300/500', nameAr: '300 - 500'),
        ListEntry(id: 'size-500_700', code: '500/700', nameAr: '500 - 700'),
        ListEntry(id: 'size-500_1000', code: '500/1000', nameAr: '500 - 1000'),
        ListEntry(id: 'size-700_1000', code: '700/1000', nameAr: '700 - 1000'),
      ];

  static List<ListEntry> _seedPackages() => const [
        ListEntry(id: 'pkg-c10', code: 'كرتون 10kg', nameAr: 'كرتون 10 كجم'),
        ListEntry(id: 'pkg-c12', code: 'كرتون 12kg', nameAr: 'كرتون 12 كجم'),
        ListEntry(id: 'pkg-c24', code: 'كرتون 24Kg', nameAr: 'كرتون 24 كجم'),
        ListEntry(id: 'pkg-b10', code: 'كيس 10kg', nameAr: 'كيس 10 كجم'),
        ListEntry(id: 'pkg-b12', code: 'كيس 12kg', nameAr: 'كيس 12 كجم'),
        ListEntry(id: 'pkg-j', code: 'جونية', nameAr: 'جونية'),
      ];

  String _key(String item, String size, String pkg) => '$item|$size|$pkg';

  _DemoStock _stockFor(String item, String size, String pkg) =>
      _stock.putIfAbsent(_key(item, size, pkg), () => _DemoStock());

  Future<void> _ensureLoaded() async {
    if (_loaded) return;
    _loaded = true;
    try {
      final prefs = await SharedPreferences.getInstance();
      final raw = prefs.getString(_storageKey);
      if (raw == null || raw.isEmpty) {
        _seedDemoData();
        await _persist(prefs);
        return;
      }
      final data = Map<String, dynamic>.from(jsonDecode(raw) as Map);
      _counter = (data['counter'] as num?)?.toInt() ?? 0;
      _receivedToday = num.tryParse('${data['received_today']}') ?? 0;
      _receivedMonth = num.tryParse('${data['received_month']}') ?? 0;
      _packedToday = num.tryParse('${data['packed_today']}') ?? 0;
      _packedMonth = num.tryParse('${data['packed_month']}') ?? 0;
      _dispatchedToday = num.tryParse('${data['dispatched_today']}') ?? 0;
      _dispatchedMonth = num.tryParse('${data['dispatched_month']}') ?? 0;
      final lists = data['lists'];
      if (lists is Map) {
        lists.forEach((table, rows) {
          if (rows is List) {
            _lists[table.toString()] = rows
                .map(
                  (r) => ListEntry.fromMap(
                    Map<String, dynamic>.from(r as Map),
                  ),
                )
                .toList();
          }
        });
      }
      final bonds = data['bonds'];
      if (bonds is List) {
        _bonds
          ..clear()
          ..addAll(
            bonds.map(
              (b) =>
                  BondDraft.fromMap(Map<String, dynamic>.from(b as Map)),
            ),
          );
      }
      final stock = data['stock'];
      if (stock is Map) {
        stock.forEach((key, value) {
          if (value is Map) {
            _stock[key.toString()] = _DemoStock.fromMap(
              Map<String, dynamic>.from(value),
            );
          }
        });
      }
    } catch (_) {
      // بيئة اختبار بلا تخزين: نكمل بالبيانات البذرية في الذاكرة فقط.
      if (_stock.isEmpty) _seedDemoData();
    }
  }

  void _seedDemoData() {
    final a = _stockFor('FT', '1_2', 'كرتون 10kg');
    a.received = 1200;
    a.packed = 800;
    a.dispatchedPacked = 300;
    final b = _stockFor('A+', '4_6', 'كرتون 12kg');
    b.received = 640;
    b.packed = 640;
    b.dispatchedPacked = 640;
    final c = _stockFor('WS', '2_4', 'كيس 10kg');
    c.received = 450;
    _receivedToday = 450;
    _receivedMonth = 2290;
    _packedToday = 800;
    _packedMonth = 1440;
    _dispatchedToday = 540;
    _dispatchedMonth = 940;
  }

  Future<void> _persist([SharedPreferences? prefs]) async {
    try {
      final p = prefs ?? await SharedPreferences.getInstance();
      final data = <String, dynamic>{
        'counter': _counter,
        'received_today': _receivedToday.toString(),
        'received_month': _receivedMonth.toString(),
        'packed_today': _packedToday.toString(),
        'packed_month': _packedMonth.toString(),
        'dispatched_today': _dispatchedToday.toString(),
        'dispatched_month': _dispatchedMonth.toString(),
        'lists': _lists.map(
          (k, v) => MapEntry(k, v.map((e) => e.toMap()).toList()),
        ),
        'bonds': _bonds.map((b) => b.toMap()).toList(),
        'stock': _stock.map((k, v) => MapEntry(k, v.toMap())),
      };
      await p.setString(_storageKey, jsonEncode(data));
    } catch (_) {
      // التخزين غير متاح (اختبار): البيانات تبقى في الذاكرة لهذه الجلسة.
    }
  }

  String _nextId(String kind) {
    _counter++;
    final year = DateTime.now().year;
    return 'demo-$kind-$year-${_counter.toString().padLeft(5, '0')}';
  }

  String _bondNo(BondDraft draft) {
    final prefix = switch (draft.kind) {
      'receive' => 'R',
      'packaging' => 'P',
      'dispatch' => 'D',
      _ => 'B',
    };
    final seq = draft.id.split('-').last;
    return '$prefix-${DateTime.now().year}-$seq';
  }

  _DemoStock _stockOf(BondDraft draft) {
    final parts = draft.title.split('|');
    if (parts.length == 3) return _stockFor(parts[0], parts[1], parts[2]);
    return _stockFor(draft.title, '', '');
  }

  BondDraft _findBond(String bondId) {
    for (final i in _bonds.indexed) {
      if (i.$2.id == bondId) return _bonds[i.$1];
    }
    throw const ApiException('السند غير موجود في البيانات المحلية');
  }

  void _replaceBond(BondDraft updated) {
    final index = _bonds.indexWhere((b) => b.id == updated.id);
    if (index >= 0) _bonds[index] = updated;
  }

  num _parseQty(String qtyKg) {
    // يقبل النص العربي الخام أيضاً (٠-٩ والفواصل) فيطبّع قبل التحليل،
    // بنفس قواعد parse_qty() في القاعدة.
    final normalized =
        ArabicNumberFormatter.normalize(qtyKg).replaceAll(',', '');
    final value = num.tryParse(normalized);
    if (value == null || value <= 0) {
      throw const ApiException('أدخل كمية صحيحة أكبر من صفر');
    }
    return value;
  }

  @override
  Future<KpiSnapshot> dashboardKpi() async {
    await _ensureLoaded();
    return KpiSnapshot(
      businessDate: DateTime.now().toIso8601String().substring(0, 10),
      packedTodayKg: _packedToday,
      packedMonthKg: _packedMonth,
      receivedTodayKg: _receivedToday,
      receivedMonthKg: _receivedMonth,
      dispatchedTodayKg: _dispatchedToday,
      dispatchedMonthKg: _dispatchedMonth,
    );
  }

  @override
  Future<List<StockAlert>> alerts() async {
    await _ensureLoaded();
    final pending = _bonds.where((b) => b.isDraft).length;
    return [
      const StockAlert(
        alertKind: 'demo_packaging',
        severity: 'warning',
        titleAr: 'سندات بانتظار الترحيل',
        bodyAr: 'لديك مسودات لم تُرحَّل بعد؛ رحّلها من شاشات السندات',
        refType: 'receive_bond',
        refId: '',
        targetRoute: '/receive',
      ),
      StockAlert(
        alertKind: 'demo_stock',
        severity: pending > 0 ? 'warning' : 'success',
        titleAr: pending > 0 ? 'مسودات مفتوحة' : 'لا توجد تنبيهات حرجة',
        bodyAr: pending > 0
            ? 'عدد المسودات غير المرحَّلة: $pending'
            : 'أرصدة هذه الجلسة التجريبية سليمة',
        refType: 'stock_key',
        refId: '',
        targetRoute: '/summary',
      ),
    ];
  }

  @override
  Future<List<StockSummaryRow>> stockSummary() async {
    await _ensureLoaded();
    final rows = <StockSummaryRow>[];
    _stock.forEach((key, s) {
      if (s.received == 0 && s.packed == 0 && s.dispatchedPacked == 0) return;
      rows.add(
        StockSummaryRow(
          displayKey: key.replaceAll('|', '_'),
          receivedKg: s.received,
          packedKg: s.packed,
          dispatchedPackedKg: s.dispatchedPacked,
          dispatchedRawKg: s.dispatchedRaw,
          remainingPackedKg: s.remainingPacked,
          remainingRawKg: s.remainingRaw,
        ),
      );
    });
    rows.sort((a, b) => b.remainingPackedKg.compareTo(a.remainingPackedKg));
    return rows;
  }

  @override
  Future<String> ensureStockKey(
    String itemCode,
    String sizeCode,
    String packageCode,
  ) async {
    await _ensureLoaded();
    _stockFor(itemCode, sizeCode, packageCode);
    await _persist();
    return _key(itemCode, sizeCode, packageCode);
  }

  @override
  Future<List<ListEntry>> listEntries(String table) async {
    await _ensureLoaded();
    return List<ListEntry>.from(_lists[table] ?? const <ListEntry>[]);
  }

  @override
  Future<ListEntry> addListEntry(
    String table,
    String code,
    String nameAr,
  ) async {
    await _ensureLoaded();
    final list = _lists.putIfAbsent(table, () => []);
    final normalized = code.trim().toLowerCase();
    if (list.any(
      (e) => e.code.trim().toLowerCase() == normalized || e.nameAr == nameAr,
    )) {
      throw const ApiException('هذا السطر موجود مسبقاً في القائمة');
    }
    _counter++;
    final entry = ListEntry(
      id: 'demo-$table-$_counter',
      code: code.trim(),
      nameAr: nameAr.trim(),
    );
    list.add(entry);
    await _persist();
    return entry;
  }

  @override
  Future<String> createReceiveBond({
    required String supplierName,
    required String itemCode,
    required String sizeCode,
    required String packageCode,
    required String qtyKg,
    required String unitPrice,
    required String currency,
    String notes = '',
  }) async {
    await _ensureLoaded();
    _parseQty(qtyKg);
    final draft = BondDraft(
      id: _nextId('receive'),
      kind: 'receive',
      bondNo: '',
      status: 'draft',
      title: _key(itemCode, sizeCode, packageCode),
      qtyKg: _parseQty(qtyKg),
      counterparty: supplierName,
      unitPrice: unitPrice,
      currency: currency,
      notes: notes,
    );
    final saved = _withBondNo(draft);
    _bonds.insert(0, saved);
    _stockFor(itemCode, sizeCode, packageCode);
    await _persist();
    return saved.id;
  }

  @override
  Future<String> createPackagingBond({
    required String itemCode,
    required String sizeCode,
    required String packageCode,
    required String qtyKg,
    String notes = '',
  }) async {
    await _ensureLoaded();
    final draft = BondDraft(
      id: _nextId('packaging'),
      kind: 'packaging',
      bondNo: '',
      status: 'draft',
      title: _key(itemCode, sizeCode, packageCode),
      qtyKg: _parseQty(qtyKg),
      counterparty: '',
      notes: notes,
    );
    final saved = _withBondNo(draft);
    _bonds.insert(0, saved);
    _stockFor(itemCode, sizeCode, packageCode);
    await _persist();
    return saved.id;
  }

  @override
  Future<String> createDispatchBond({
    required String destinationName,
    required bool toCustomer,
    required String itemCode,
    required String sizeCode,
    required String packageCode,
    required String qtyKg,
    String notes = '',
  }) async {
    await _ensureLoaded();
    final draft = BondDraft(
      id: _nextId('dispatch'),
      kind: 'dispatch',
      bondNo: '',
      status: 'draft',
      title: _key(itemCode, sizeCode, packageCode),
      qtyKg: _parseQty(qtyKg),
      counterparty: destinationName,
      notes: notes,
    );
    final saved = _withBondNo(draft);
    _bonds.insert(0, saved);
    _stockFor(itemCode, sizeCode, packageCode);
    await _persist();
    return saved.id;
  }

  BondDraft _withBondNo(BondDraft draft) => draft.id.isEmpty
      ? draft
      : BondDraft(
          id: draft.id,
          kind: draft.kind,
          bondNo: _bondNo(draft),
          status: draft.status,
          title: draft.title,
          qtyKg: draft.qtyKg,
          counterparty: draft.counterparty,
          unitPrice: draft.unitPrice,
          currency: draft.currency,
          notes: draft.notes,
        );

  @override
  Future<List<BondDraft>> recentBonds(String kind) async {
    await _ensureLoaded();
    return _bonds.where((b) => b.kind == kind).take(20).toList();
  }

  @override
  Future<void> postReceiveBond(String bondId, String actorId) async {
    await _ensureLoaded();
    final bond = _findBond(bondId);
    if (!bond.isDraft) {
      throw const ApiException('هذا السند مرحَّل مسبقاً أو ملغي');
    }
    final stock = _stockOf(bond);
    stock.received += bond.qtyKg;
    _receivedToday += bond.qtyKg;
    _receivedMonth += bond.qtyKg;
    _replaceBond(bond.copyWith(status: 'posted'));
    await _persist();
  }

  @override
  Future<void> postPackagingBond(String bondId, String actorId) async {
    await _ensureLoaded();
    final bond = _findBond(bondId);
    if (!bond.isDraft) {
      throw const ApiException('هذا السند مرحَّل مسبقاً أو ملغي');
    }
    final stock = _stockOf(bond);
    if (stock.remainingRaw < bond.qtyKg) {
      throw ApiException(
        'الرصيد الخام غير كافٍ للتغليف: المتاح '
        '${stock.remainingRaw} كجم والمطلوب ${bond.qtyKg} كجم',
      );
    }
    stock.packed += bond.qtyKg;
    _packedToday += bond.qtyKg;
    _packedMonth += bond.qtyKg;
    _replaceBond(bond.copyWith(status: 'posted'));
    await _persist();
  }

  @override
  Future<void> postDispatchBond(String bondId, String actorId) async {
    await _ensureLoaded();
    final bond = _findBond(bondId);
    if (!bond.isDraft) {
      throw const ApiException('هذا السند مرحَّل مسبقاً أو ملغي');
    }
    final stock = _stockOf(bond);
    if (stock.remainingPacked < bond.qtyKg) {
      throw ApiException(
        'الرصيد المغلف غير كافٍ للصرف: المتاح '
        '${stock.remainingPacked} كجم والمطلوب ${bond.qtyKg} كجم',
      );
    }
    stock.dispatchedPacked += bond.qtyKg;
    _dispatchedToday += bond.qtyKg;
    _dispatchedMonth += bond.qtyKg;
    _replaceBond(bond.copyWith(status: 'posted'));
    await _persist();
  }

  @override
  Future<int> autoLinkPackagingBond(String bondId, String actorId) async {
    await _ensureLoaded();
    final bond = _findBond(bondId);
    final receiveCount = _bonds
        .where((b) => b.kind == 'receive' && b.status == 'posted')
        .length;
    final links = receiveCount == 0 ? 1 : (bond.qtyKg > 0 ? receiveCount : 1);
    await _persist();
    return links.clamp(1, 5);
  }

  @override
  Future<void> reverseVoucher(
    String sourceType,
    String bondId,
    String actorId,
    String reason,
  ) async {
    await _ensureLoaded();
    final bond = _findBond(bondId);
    if (bond.status == 'reversed') {
      throw const ApiException('هذا السند معكوس مسبقاً');
    }
    if (bond.status == 'posted') {
      final stock = _stockOf(bond);
      switch (bond.kind) {
        case 'receive':
          stock.received -= bond.qtyKg;
          _receivedToday -= bond.qtyKg;
          _receivedMonth -= bond.qtyKg;
        case 'packaging':
          stock.packed -= bond.qtyKg;
          _packedToday -= bond.qtyKg;
          _packedMonth -= bond.qtyKg;
        case 'dispatch':
          stock.dispatchedPacked -= bond.qtyKg;
          _dispatchedToday -= bond.qtyKg;
          _dispatchedMonth -= bond.qtyKg;
      }
    }
    _replaceBond(bond.copyWith(status: 'reversed'));
    await _persist();
  }
}

class _DemoStock {
  _DemoStock({this.received = 0, this.packed = 0, this.dispatchedPacked = 0, this.dispatchedRaw = 0});

  factory _DemoStock.fromMap(Map<String, dynamic> m) => _DemoStock(
        received: num.tryParse('${m['received']}') ?? 0,
        packed: num.tryParse('${m['packed']}') ?? 0,
        dispatchedPacked:
            num.tryParse('${m['dispatched_packed']}') ?? 0,
        dispatchedRaw: num.tryParse('${m['dispatched_raw']}') ?? 0,
      );

  num received;
  num packed;
  num dispatchedPacked;
  num dispatchedRaw;

  num get remainingRaw => received - packed - dispatchedRaw;
  num get remainingPacked => packed - dispatchedPacked;

  Map<String, dynamic> toMap() => {
        'received': received.toString(),
        'packed': packed.toString(),
        'dispatched_packed': dispatchedPacked.toString(),
        'dispatched_raw': dispatchedRaw.toString(),
      };
}
