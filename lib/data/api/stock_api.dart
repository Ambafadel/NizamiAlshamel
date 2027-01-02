import 'package:supabase_flutter/supabase_flutter.dart';

import '../models/catalog.dart';
import '../models/dashboard.dart';

/// فشل مُترجَم للمستخدم من SQLSTATE / رسالة القاعدة.
class ApiException implements Exception {
  const ApiException(this.messageAr, {this.sqlState});

  final String messageAr;
  final String? sqlState;

  @override
  String toString() => messageAr;
}

/// العقد بين الواجهة والخلفية. كل عمليات الكتابة تمرّ عبر RPCs الذرّية،
/// فلا تستطيع الواجهة تجاوز حارس الرصيد أو آلة حالة السندات.
///
/// للعقد تنفيذان: [SupabaseStockApi] الحقيقي، و`DemoStockApi` المحلي
/// (انظر demo_stock_api.dart) الذي يحاكي نفس العقد ونفس قواعد العمل
/// عند غياب إعدادات الخادم.
abstract interface class StockApi {
  Future<KpiSnapshot> dashboardKpi();
  Future<List<StockAlert>> alerts();
  Future<List<StockSummaryRow>> stockSummary();

  Future<String> ensureStockKey(
    String itemCode,
    String sizeCode,
    String packageCode,
  );
  Future<void> postReceiveBond(String bondId, String actorId);
  Future<void> postPackagingBond(String bondId, String actorId);
  Future<void> postDispatchBond(String bondId, String actorId);
  Future<int> autoLinkPackagingBond(String bondId, String actorId);
  Future<void> reverseVoucher(
    String sourceType,
    String bondId,
    String actorId,
    String reason,
  );

  /// القوائم المرجعية. [table] هي إحدى: items | sizes | packages.
  Future<List<ListEntry>> listEntries(String table);

  /// إضافة سطر جديد إلى قائمة مرجعية (يُرفض التكرار بحسب التطبيع العربي).
  Future<ListEntry> addListEntry(String table, String code, String nameAr);

  /// إنشاء سند استلام (مسودة) بسطر واحد، وإرجاع معرّفه.
  /// [qtyKg]/[unitPrice] نصّان رقميان (`numeric`) لا `double`.
  Future<String> createReceiveBond({
    required String supplierName,
    required String itemCode,
    required String sizeCode,
    required String packageCode,
    required String qtyKg,
    required String unitPrice,
    required String currency,
    String notes = '',
  });

  /// إنشاء سند تغليف (مسودة) بسطر واحد، وإرجاع معرّفه.
  Future<String> createPackagingBond({
    required String itemCode,
    required String sizeCode,
    required String packageCode,
    required String qtyKg,
    String notes = '',
  });

  /// إنشاء سند صرف (مسودة) بسطر واحد، وإرجاع معرّفه.
  /// [toCustomer] = true لعميل، false لجهة/وجهة تصدير.
  Future<String> createDispatchBond({
    required String destinationName,
    required bool toCustomer,
    required String itemCode,
    required String sizeCode,
    required String packageCode,
    required String qtyKg,
    String notes = '',
  });

  /// أحدث السندات من نوعٍ ما: receive | packaging | dispatch.
  Future<List<BondDraft>> recentBonds(String kind);
}

class SupabaseStockApi implements StockApi {
  SupabaseStockApi(this._client);

  final SupabaseClient _client;

  String get _actorId {
    final user = _client.auth.currentUser;
    if (user == null) throw const ApiException('انتهت الجلسة؛ أعد تسجيل الدخول');
    return user.id;
  }

  /// يُمرَّر المنفذ صراحةً إلى كل RPC: لا يصح الاعتماد على `set_config` في
  /// طلب PostgREST منفصل لأن تجمع الاتصالات قد يعيد توجيه الطلب التالي.
  /// وتقرأ triggers القاعدة `app_actor()` الذي يغطي أيضاً JWT claim (الترحيل 0010).
  Future<dynamic> _rpc(String fn, Map<String, dynamic> params) async {
    try {
      return await _client.rpc(fn, params: params);
    } on PostgrestException catch (e) {
      throw ApiException(_translate(e.message), sqlState: e.code);
    }
  }

  @override
  Future<KpiSnapshot> dashboardKpi() async {
    final rows = await _client.from('v_dashboard_kpi').select();
    if (rows.isEmpty) return KpiSnapshot.empty;
    return KpiSnapshot.fromMap(Map<String, dynamic>.from(rows.first as Map));
  }

  @override
  Future<List<StockAlert>> alerts() async {
    final rows = await _client.from('v_alerts').select().limit(50);
    return rows
        .map((r) => StockAlert.fromMap(Map<String, dynamic>.from(r as Map)))
        .toList();
  }

  @override
  Future<List<StockSummaryRow>> stockSummary() async {
    final rows = await _client.from('v_stock_summary').select().limit(200);
    return rows
        .map(
          (r) => StockSummaryRow.fromMap(Map<String, dynamic>.from(r as Map)),
        )
        .toList();
  }

  @override
  Future<String> ensureStockKey(
    String itemCode,
    String sizeCode,
    String packageCode,
  ) async =>
      (await _rpc('ensure_stock_key', {
        'p_item_code': itemCode,
        'p_size_code': sizeCode,
        'p_package_code': packageCode,
      })) as String;

  @override
  Future<void> postReceiveBond(String bondId, String actorId) async =>
      await _rpc('post_receive_bond', {'p_bond_id': bondId, 'p_actor': actorId});

  @override
  Future<void> postPackagingBond(String bondId, String actorId) async =>
      await _rpc('post_packaging_bond', {
        'p_bond_id': bondId,
        'p_actor': actorId,
      });

  @override
  Future<void> postDispatchBond(String bondId, String actorId) async =>
      await _rpc('post_dispatch_bond', {
        'p_bond_id': bondId,
        'p_actor': actorId,
      });

  @override
  Future<int> autoLinkPackagingBond(String bondId, String actorId) async =>
      (await _rpc('auto_link_packaging_bond', {
        'p_bond_id': bondId,
        'p_actor': actorId,
      })) as int;

  @override
  Future<void> reverseVoucher(
    String sourceType,
    String bondId,
    String actorId,
    String reason,
  ) async => await _rpc('reverse_voucher', {
    'p_source_type': sourceType,
    'p_bond_id': bondId,
    'p_actor': actorId,
    'p_reason': reason,
  });

  // ── القوائم المرجعية ──────────────────────────────────────────────────

  static const _listTables = {'items', 'sizes', 'packages'};

  void _checkTable(String table) {
    if (!_listTables.contains(table)) {
      throw ApiException('جدول قائمة غير معروف: $table');
    }
  }

  @override
  Future<List<ListEntry>> listEntries(String table) async {
    _checkTable(table);
    final rows = await _client
        .from(table)
        .select('id, code, name_ar')
        .order('code')
        .limit(500);
    return rows
        .map((r) => ListEntry.fromMap(Map<String, dynamic>.from(r as Map)))
        .toList();
  }

  @override
  Future<ListEntry> addListEntry(
    String table,
    String code,
    String nameAr,
  ) async {
    _checkTable(table);
    try {
      final row = await _client
          .from(table)
          .insert({'code': code, 'name_ar': nameAr})
          .select('id, code, name_ar')
          .single();
      return ListEntry.fromMap(Map<String, dynamic>.from(row as Map));
    } on PostgrestException catch (e) {
      throw ApiException(_translate(e.message), sqlState: e.code);
    }
  }

  /// إيجاد شريك (مورد/عميل/جهة) بالاسم العربي أو إنشاؤه؛ التكرار بالاسم
  /// المطبَّع ممنوع بقيد فريد في القاعدة (انظر partners_kind_name_uniq).
  Future<String> _ensurePartner(String kind, String nameAr) async {
    final existing = await _client
        .from('partners')
        .select('id')
        .eq('kind', kind)
        .eq('name_ar', nameAr)
        .limit(1);
    if (existing.isNotEmpty) return (existing.first as Map)['id'].toString();
    final row = await _client
        .from('partners')
        .insert({'kind': kind, 'name_ar': nameAr})
        .select('id')
        .single();
    return (row as Map)['id'].toString();
  }

  // مفتاح idempotency (UUID) جديد لكل محاولة حفظ من الواجهة: إعادة النقر
  // على «حفظ» بعد نجاح جزئي لا تنشئ سنداً مكرراً لأن القاعدة ترفض التكرار.
  // العمود في القاعدة من نوع uuid، فيُولَّد هنا بصيغة سداسية عشرية صحيحة.
  static int _idempotencyCounter = 0;
  String _newIdempotencyKey() {
    _idempotencyCounter++;
    final seed =
        DateTime.now().microsecondsSinceEpoch ^
        (_actorId.hashCode.abs() << 7) ^
        (_idempotencyCounter * 2654435761);
    // لا نستخدم ثابت 64-بت: مترجم الويب (dart2js) يرفض أي literal أكبر
    // من دقة JavaScript. نركّب السداسي عشري من نصفين 32-بت آمنين.
    final lo = seed & 0xFFFFFFFF;
    final hi = (seed >> 32) & 0xFFFFFFFF;
    final hex =
        hi.toRadixString(16).padLeft(8, '0') + lo.toRadixString(16).padLeft(8, '0');
    final part1 = hex.substring(0, 8);
    final part2 = hex.substring(8, 12);
    final part3 = '4${hex.substring(13, 16)}';
    final part4 = ((seed >> 4) & 0x3FFF).toUnsigned(14).toRadixString(16).padLeft(4, '0');
    final part5 = hex.padLeft(12, '0').substring(0, 12);
    return '$part1-$part2-$part3-$part4-$part5';
  }

  Future<String> _insertBond(
    String table,
    Map<String, dynamic> header,
    Future<void> Function(String bondId, String stockKeyId) insertLine,
    String itemCode,
    String sizeCode,
    String packageCode,
  ) async {
    try {
      final keyId = await ensureStockKey(itemCode, sizeCode, packageCode);
      final row = await _client
          .from(table)
          .insert({...header, 'idempotency_key': _newIdempotencyKey()})
          .select('id')
          .single();
      final bondId = (row as Map)['id'].toString();
      await insertLine(bondId, keyId);
      return bondId;
    } on PostgrestException catch (e) {
      throw ApiException(_translate(e.message), sqlState: e.code);
    }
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
    final supplierId = await _ensurePartner('supplier', supplierName);
    return _insertBond(
      'receive_bonds',
      {
        'supplier_id': supplierId,
        if (notes.isNotEmpty) 'notes': notes,
        'currency': currency.toUpperCase(),
      },
      (bondId, keyId) async {
        await _client.from('receive_bond_lines').insert({
          'bond_id': bondId,
          'line_no': 1,
          'stock_key_id': keyId,
          'qty_kg': qtyKg,
          'unit_price': unitPrice.isEmpty ? '0' : unitPrice,
        });
      },
      itemCode,
      sizeCode,
      packageCode,
    );
  }

  @override
  Future<String> createPackagingBond({
    required String itemCode,
    required String sizeCode,
    required String packageCode,
    required String qtyKg,
    String notes = '',
  }) async {
    return _insertBond(
      'packaging_bonds',
      {if (notes.isNotEmpty) 'notes': notes},
      (bondId, keyId) async {
        await _client.from('packaging_bond_lines').insert({
          'bond_id': bondId,
          'line_no': 1,
          'stock_key_id': keyId,
          'qty_kg': qtyKg,
        });
      },
      itemCode,
      sizeCode,
      packageCode,
    );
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
    final kind = toCustomer ? 'customer' : 'destination';
    final partnerId = await _ensurePartner(kind, destinationName);
    return _insertBond(
      'dispatch_bonds',
      {
        toCustomer ? 'customer_id' : 'destination_id': partnerId,
        if (notes.isNotEmpty) 'notes': notes,
      },
      (bondId, keyId) async {
        await _client.from('dispatch_bond_lines').insert({
          'bond_id': bondId,
          'line_no': 1,
          'stock_key_id': keyId,
          'qty_kg': qtyKg,
        });
      },
      itemCode,
      sizeCode,
      packageCode,
    );
  }

  @override
  Future<List<BondDraft>> recentBonds(String kind) async {
    final (table, lineTable) = switch (kind) {
      'receive' => ('receive_bonds', 'receive_bond_lines'),
      'packaging' => ('packaging_bonds', 'packaging_bond_lines'),
      'dispatch' => ('dispatch_bonds', 'dispatch_bond_lines'),
      _ => throw const ApiException('نوع سند غير معروف'),
    };
    final rows = await _client
        .from(table)
        .select(
          'id, bond_no, status, notes, $lineTable(qty_kg, stock_key_id, '
          'stock_keys(display_key))',
        )
        .order('created_at', ascending: false)
        .limit(20);
    return rows.map((r) {
      final m = Map<String, dynamic>.from(r as Map);
      final lines = (m[lineTable] as List?) ?? const [];
      num qty = 0;
      var title = '';
      if (lines.isNotEmpty) {
        final first = Map<String, dynamic>.from(lines.first as Map);
        qty = num.tryParse((first['qty_kg'] ?? '0').toString()) ?? 0;
        final sk = first['stock_keys'];
        if (sk is Map) {
          title = (sk['display_key'] ?? '').toString();
        }
      }
      return BondDraft(
        id: (m['id'] ?? '').toString(),
        kind: kind,
        bondNo: (m['bond_no'] ?? '').toString(),
        status: (m['status'] ?? 'draft').toString(),
        title: title,
        qtyKg: qty,
        counterparty: '',
        notes: (m['notes'] ?? '').toString(),
      );
    }).toList();
  }

  static String _translate(String raw) {
    if (raw.contains('insufficient stock')) {
      return 'الرصيد غير كافٍ للصرف؛ راجع الكمية المتاحة';
    }
    if (raw.contains('self-approval')) return 'لا يجوز اعتماد السند من منشئه';
    if (raw.contains('append-only') || raw.contains('immutable')) {
      return 'السند مرحَّل ولا يمكن تعديله؛ استخدم «عكس السند»';
    }
    if (raw.contains('duplicate key')) return 'هذا السند مسجَّل مسبقاً (طلب مكرر)';
    if (raw.contains('journal')) return 'القيد غير متوازن؛ راجع المدين والدائن';
    if (raw.contains('idempotency')) {
      return 'هذا السند مسجَّل مسبقاً (طلب مكرر)';
    }
    return raw;
  }
}
