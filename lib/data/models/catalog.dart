/// نماذج القوائم المرجعية والسندات الحديثة، مطابقة لجداول
/// `items` / `sizes` / `packages` / `partners` وسندات الاستلام والتغليف
/// والصرف في supabase/migrations/.
///
/// القوائم وسندات الوضع التجريبي تُقرأ/تُكتب من نفس هذا العقد،
/// فتبقى الواجهة واحدة في الوضعين.
library catalog;

/// سطر في قائمة مرجعية: رمز تجاري (FT، 1_2، كرتون 10kg...) واسم عربي.
class ListEntry {
  const ListEntry({required this.id, required this.code, required this.nameAr});

  factory ListEntry.fromMap(Map<String, dynamic> m) => ListEntry(
        id: (m['id'] ?? '').toString(),
        code: (m['code'] ?? '').toString(),
        nameAr: (m['name_ar'] ?? '').toString(),
      );

  final String id;
  final String code;
  final String nameAr;

  /// الاسم المعروض في القوائم المنسدلة: الاسم العربي مع الرمز بين قوسين.
  String get label => code.isEmpty ? nameAr : '$nameAr ($code)';

  Map<String, dynamic> toMap() => {'id': id, 'code': code, 'name_ar': nameAr};
}

/// سند حُفظ (مسودة أو مرحَّل...) كما تعرضه شاشات الاستلام/التغليف/الصرف
/// في قسم «السندات الأخيرة» مع أزرار الترحيل والربط التلقائي.
class BondDraft {
  const BondDraft({
    required this.id,
    required this.kind,
    required this.bondNo,
    required this.status,
    required this.title,
    required this.qtyKg,
    required this.counterparty,
    this.unitPrice = '',
    this.currency = '',
    this.notes = '',
  });

  factory BondDraft.fromMap(Map<String, dynamic> m) => BondDraft(
        id: (m['id'] ?? '').toString(),
        kind: (m['kind'] ?? '').toString(),
        bondNo: (m['bond_no'] ?? '').toString(),
        status: (m['status'] ?? 'draft').toString(),
        title: (m['title'] ?? '').toString(),
        qtyKg: num.tryParse((m['qty_kg'] ?? '0').toString()) ?? 0,
        counterparty: (m['counterparty'] ?? '').toString(),
        unitPrice: (m['unit_price'] ?? '').toString(),
        currency: (m['currency'] ?? '').toString(),
        notes: (m['notes'] ?? '').toString(),
      );

  final String id;

  /// receive | packaging | dispatch
  final String kind;
  final String bondNo;

  /// draft | approved | posted | locked | reversed
  final String status;

  /// وصف الصنف/المقاس/العبوة كما يظهر للمستخدم.
  final String title;
  final num qtyKg;

  /// المورد (استلام) أو جهة الصرف (صرف)؛ فارغ للتغليف.
  final String counterparty;
  final String unitPrice;
  final String currency;
  final String notes;

  bool get isDraft => status == 'draft';

  BondDraft copyWith({String? status}) => BondDraft(
        id: id,
        kind: kind,
        bondNo: bondNo,
        status: status ?? this.status,
        title: title,
        qtyKg: qtyKg,
        counterparty: counterparty,
        unitPrice: unitPrice,
        currency: currency,
        notes: notes,
      );

  Map<String, dynamic> toMap() => {
        'id': id,
        'kind': kind,
        'bond_no': bondNo,
        'status': status,
        'title': title,
        'qty_kg': qtyKg.toString(),
        'counterparty': counterparty,
        'unit_price': unitPrice,
        'currency': currency,
        'notes': notes,
      };
}
