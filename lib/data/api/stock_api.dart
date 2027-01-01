import 'package:supabase_flutter/supabase_flutter.dart';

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
abstract interface class StockApi {
  Future<KpiSnapshot> dashboardKpi();
  Future<List<StockAlert>> alerts();
  Future<List<StockSummaryRow>> stockSummary();

  Future<String> ensureStockKey(String itemCode, String sizeCode, String packageCode);
  Future<void> postReceiveBond(String bondId, String actorId);
  Future<void> postPackagingBond(String bondId, String actorId);
  Future<void> postDispatchBond(String bondId, String actorId);
  Future<int> autoLinkPackagingBond(String bondId, String actorId);
  Future<void> reverseVoucher(String sourceType, String bondId, String actorId, String reason);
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
    return rows.map((r) => StockAlert.fromMap(Map<String, dynamic>.from(r as Map))).toList();
  }

  @override
  Future<List<StockSummaryRow>> stockSummary() async {
    final rows = await _client.from('v_stock_summary').select().limit(200);
    return rows.map((r) => StockSummaryRow.fromMap(Map<String, dynamic>.from(r as Map))).toList();
  }

  @override
  Future<String> ensureStockKey(String itemCode, String sizeCode, String packageCode) async =>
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
      await _rpc('post_packaging_bond', {'p_bond_id': bondId, 'p_actor': actorId});

  @override
  Future<void> postDispatchBond(String bondId, String actorId) async =>
      await _rpc('post_dispatch_bond', {'p_bond_id': bondId, 'p_actor': actorId});

  @override
  Future<int> autoLinkPackagingBond(String bondId, String actorId) async =>
      (await _rpc('auto_link_packaging_bond', {'p_bond_id': bondId, 'p_actor': actorId})) as int;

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
    return raw;
  }
}
