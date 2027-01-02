import 'package:flutter_test/flutter_test.dart';
import 'package:nizam_alshamel/core/i18n/number_input.dart';
import 'package:nizam_alshamel/data/api/demo_stock_api.dart';
import 'package:nizam_alshamel/data/api/stock_api.dart';
import 'package:shared_preferences/shared_preferences.dart';

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  group('ArabicNumberFormatter', () {
    test('يحوّل الأرقام العربية والفواصل إلى صيغة numeric', () {
      expect(ArabicNumberFormatter.toNumericText('١٬٢٣٤٫٥'), '1234.5');
      expect(ArabicNumberFormatter.toNumericText('250'), '250');
      expect(ArabicNumberFormatter.toNumericText(''), isNull);
      expect(ArabicNumberFormatter.toNumericText('abc'), isNull);
    });
  });

  group('DemoStockApi', () {
    setUp(() {
      SharedPreferences.setMockInitialValues({});
    });

    test('الاستلام ثم التغليف ثم الصرف يحرّكون الأرصدة والمؤشرات', () async {
      final api = DemoStockApi();

      final receiveId = await api.createReceiveBond(
        supplierName: 'مورد تجريبي',
        itemCode: 'FT',
        sizeCode: '1_2',
        packageCode: 'كرتون 10kg',
        qtyKg: '١٠٠',
        unitPrice: '10',
        currency: 'YER',
      );
      await api.postReceiveBond(receiveId, 'demo');
      var kpi = await api.dashboardKpi();
      expect(kpi.receivedTodayKg, greaterThanOrEqualTo(100));

      final packId = await api.createPackagingBond(
        itemCode: 'FT',
        sizeCode: '1_2',
        packageCode: 'كرتون 10kg',
        qtyKg: '40',
      );
      await api.postPackagingBond(packId, 'demo');

      final summary = await api.stockSummary();
      final row = summary.firstWhere((r) => r.displayKey.contains('FT'));
      // بذرية FT: مغلف 800 − مصروف 300 = 500 متبقٍ، ثم تغليف +40.
      expect(row.remainingPackedKg, 540);

      final dispatchId = await api.createDispatchBond(
        destinationName: 'عميل تجريبي',
        toCustomer: true,
        itemCode: 'FT',
        sizeCode: '1_2',
        packageCode: 'كرتون 10kg',
        qtyKg: '10',
      );
      await api.postDispatchBond(dispatchId, 'demo');
      kpi = await api.dashboardKpi();
      expect(kpi.dispatchedTodayKg, greaterThanOrEqualTo(550));
    });

    test('الصرف فوق الرصيد المتاح يُرفض', () async {
      final api = DemoStockApi();
      final id = await api.createDispatchBond(
        destinationName: 'عميل تجريبي',
        toCustomer: true,
        itemCode: 'IM',
        sizeCode: '2_4',
        packageCode: 'جونية',
        qtyKg: '999999',
      );
      await expectLater(
        api.postDispatchBond(id, 'demo'),
        throwsA(isA<ApiException>()),
      );
    });

    test('القوائم البذرية موجودة والإضافة تحترم التكرار', () async {
      final api = DemoStockApi();
      final items = await api.listEntries('items');
      expect(items.map((e) => e.code), contains('FT'));
      await api.addListEntry('items', 'XX', 'صنف تجريبي');
      await expectLater(
        api.addListEntry('items', 'XX', 'صنف تجريبي آخر'),
        throwsA(isA<ApiException>()),
      );
    });
  });
}
