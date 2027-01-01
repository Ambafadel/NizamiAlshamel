/// نماذج قراءة فقط تطابق أعمدة العروض المشتقة في
/// supabase/migrations/20270101090800_views.sql حرفياً.
/// التطبيق لا يكتب stock_balances ولا journal_lines مباشرة أبداً.

enum BondStatus { draft, approved, posted, locked, reversed }

BondStatus bondStatusFrom(String value) =>
    BondStatus.values.firstWhere((e) => e.name == value, orElse: () => BondStatus.draft);

num _num(Object? v) => v == null ? 0 : num.tryParse(v.toString()) ?? 0;

class KpiSnapshot {
  const KpiSnapshot({
    required this.businessDate,
    required this.packedTodayKg,
    required this.packedMonthKg,
    required this.receivedTodayKg,
    required this.receivedMonthKg,
    required this.dispatchedTodayKg,
    required this.dispatchedMonthKg,
  });

  factory KpiSnapshot.fromMap(Map<String, dynamic> m) => KpiSnapshot(
        businessDate: (m['business_date'] ?? '').toString(),
        packedTodayKg: _num(m['packed_today_kg']),
        packedMonthKg: _num(m['packed_month_kg']),
        receivedTodayKg: _num(m['received_today_kg']),
        receivedMonthKg: _num(m['received_month_kg']),
        dispatchedTodayKg: _num(m['dispatched_today_kg']),
        dispatchedMonthKg: _num(m['dispatched_month_kg']),
      );

  static const empty = KpiSnapshot(
    businessDate: '',
    packedTodayKg: 0,
    packedMonthKg: 0,
    receivedTodayKg: 0,
    receivedMonthKg: 0,
    dispatchedTodayKg: 0,
    dispatchedMonthKg: 0,
  );

  final String businessDate;
  final num packedTodayKg;
  final num packedMonthKg;
  final num receivedTodayKg;
  final num receivedMonthKg;
  final num dispatchedTodayKg;
  final num dispatchedMonthKg;
}

/// تنبيه قابل للنقر من `v_alerts`، يوجّه المستخدم إلى الشاشة المرتبطة.
class StockAlert {
  const StockAlert({
    required this.alertKind,
    required this.severity,
    required this.titleAr,
    required this.bodyAr,
    required this.refType,
    required this.refId,
    required this.targetRoute,
  });

  factory StockAlert.fromMap(Map<String, dynamic> m) {
    final refType = (m['ref_type'] ?? '').toString();
    return StockAlert(
      alertKind: (m['alert_kind'] ?? '').toString(),
      severity: (m['severity'] ?? 'info').toString(),
      titleAr: (m['title_ar'] ?? 'تنبيه').toString(),
      bodyAr: (m['body_ar'] ?? '').toString(),
      refType: refType,
      refId: m['ref_id']?.toString() ?? '',
      targetRoute: switch (refType) {
        'receive_bond' => '/receive',
        'stock_key' => '/lists',
        'journal_entry' => '/summary',
        _ => '/dashboard',
      },
    );
  }

  final String alertKind;
  final String severity;
  final String titleAr;
  final String bodyAr;
  final String refType;
  final String refId;
  final String targetRoute;
}

class StockSummaryRow {
  const StockSummaryRow({
    required this.displayKey,
    required this.receivedKg,
    required this.packedKg,
    required this.dispatchedPackedKg,
    required this.dispatchedRawKg,
    required this.remainingPackedKg,
    required this.remainingRawKg,
  });

  factory StockSummaryRow.fromMap(Map<String, dynamic> m) => StockSummaryRow(
        displayKey: (m['display_key'] ?? '').toString(),
        receivedKg: _num(m['received_kg']),
        packedKg: _num(m['packed_kg']),
        dispatchedPackedKg: _num(m['dispatched_packed_kg']),
        dispatchedRawKg: _num(m['dispatched_raw_kg']),
        remainingPackedKg: _num(m['remaining_packed_kg']),
        remainingRawKg: _num(m['remaining_raw_kg']),
      );

  final String displayKey;
  final num receivedKg;
  final num packedKg;
  final num dispatchedPackedKg;
  final num dispatchedRawKg;
  final num remainingPackedKg;
  final num remainingRawKg;
}
