import 'package:flutter/material.dart';
import 'package:go_router/go_router.dart';

import '../../core/config/env.dart';
import '../../core/i18n/number_input.dart';
import '../../core/i18n/strings.dart';
import '../../core/theme/app_theme.dart';
import '../../data/api/stock_api.dart';
import '../../data/models/dashboard.dart';
import '../stock/widgets/status_chip.dart';

/// لوحة التحكم: مؤشرات من `v_dashboard_kpi` وتنبيهات قابلة للنقر من `v_alerts`.
/// العتبات تُحسب في القاعدة، فالواجهة تعرض ولا تقرر متى يُطلق التنبيه.
class DashboardPage extends StatefulWidget {
  const DashboardPage({super.key, required this.api});

  final StockApi api;

  @override
  State<DashboardPage> createState() => _DashboardPageState();
}

class _DashboardPageState extends State<DashboardPage> {
  late Future<(KpiSnapshot, List<StockAlert>)> _future;

  @override
  void initState() {
    super.initState();
    _reload();
  }

  void _reload() {
    _future = Future.wait([
      widget.api.dashboardKpi(),
      widget.api.alerts(),
    ]).then((r) => (r[0] as KpiSnapshot, r[1] as List<StockAlert>));
  }

  @override
  Widget build(BuildContext context) {
    return FutureBuilder(
      future: _future,
      builder: (context, snap) {
        if (snap.hasError) {
          return Directionality(
            textDirection: TextDirection.rtl,
            child: Center(child: Padding(
              padding: const EdgeInsets.all(24),
              child: Column(mainAxisSize: MainAxisSize.min, children: [
                Text('تعذّر تحميل البيانات: ${snap.error}', textAlign: TextAlign.center),
                const SizedBox(height: 12),
                FilledButton(onPressed: () { setState(_reload); }, child: const Text('إعادة المحاولة')),
              ]),
            )),
          );
        }
        if (!snap.hasData) {
          return const Directionality(
            textDirection: TextDirection.rtl,
            child: Center(child: CircularProgressIndicator()),
          );
        }
        final (kpi, alerts) = snap.data!;
        return Directionality(
          textDirection: TextDirection.rtl,
          child: RefreshIndicator(
            onRefresh: () async { setState(_reload); await _future; },
            child: ListView(
              padding: const EdgeInsets.all(16),
              children: [
                if (Env.isDemo) ...[
                  const Card(
                    color: AppColors.brandTint,
                    child: Padding(
                      padding: EdgeInsets.all(14),
                      child: Row(children: [
                        Icon(Icons.science_outlined, color: AppColors.brandDark),
                        SizedBox(width: 10),
                        Expanded(child: Text(S.demoBanner)),
                      ]),
                    ),
                  ),
                  const SizedBox(height: 14),
                ],
                GridView.count(
                  crossAxisCount: MediaQuery.sizeOf(context).width >= 900 ? 4 : 2,
                  shrinkWrap: true,
                  physics: const NeverScrollableScrollPhysics(),
                  mainAxisSpacing: 12,
                  crossAxisSpacing: 12,
                  childAspectRatio: 1.45,
                  children: [
                    _KpiCard(label: S.receivedToday, value: formatKg(kpi.receivedTodayKg), icon: Icons.inventory_2_outlined),
                    _KpiCard(label: S.packedToday, value: formatKg(kpi.packedTodayKg), icon: Icons.inventory_outlined),
                    _KpiCard(label: S.dispatchedToday, value: formatKg(kpi.dispatchedTodayKg), icon: Icons.outbound_outlined),
                    _KpiCard(label: S.monthGoods, value: formatKg(kpi.receivedMonthKg), icon: Icons.calendar_month_outlined),
                  ],
                ),
                const SizedBox(height: 24),
                Row(children: [
                  const Icon(Icons.notifications_active_outlined, color: AppColors.brand),
                  const SizedBox(width: 8),
                  const Text(S.alerts, style: TextStyle(
                    fontFamily: 'ReemKufi', fontSize: 18, fontWeight: FontWeight.w700,
                  )),
                  const Spacer(),
                  Text('${alerts.length}', style: const TextStyle(color: AppColors.inkMuted)),
                ]),
                const SizedBox(height: 10),
                if (alerts.isEmpty)
                  const Card(child: Padding(
                    padding: EdgeInsets.all(20),
                    child: Text(S.noAlerts),
                  ))
                else
                  ...alerts.map((a) => Padding(
                    padding: const EdgeInsets.only(bottom: 8),
                    child: InkWell(
                      onTap: () => context.go(a.targetRoute),
                      borderRadius: BorderRadius.circular(16),
                      child: Card(
                        child: Padding(
                          padding: const EdgeInsets.all(14),
                          child: Row(children: [
                            StatusChip.fromSeverity(a.severity),
                            const SizedBox(width: 12),
                            Expanded(child: Column(
                              crossAxisAlignment: CrossAxisAlignment.start,
                              children: [
                                Text(a.titleAr, style: const TextStyle(
                                  fontFamily: 'ReemKufi', fontWeight: FontWeight.w700,
                                )),
                                const SizedBox(height: 2),
                                Text(a.bodyAr, style: const TextStyle(color: AppColors.inkMuted)),
                              ],
                            )),
                            const Icon(Icons.chevron_left, color: AppColors.inkMuted),
                          ]),
                        ),
                      ),
                    ),
                  )),
              ],
            ),
          ),
        );
      },
    );
  }
}

class _KpiCard extends StatelessWidget {
  const _KpiCard({required this.label, required this.value, required this.icon});

  final String label;
  final String value;
  final IconData icon;

  @override
  Widget build(BuildContext context) {
    return Card(
      child: Padding(
        padding: const EdgeInsets.all(14),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          mainAxisAlignment: MainAxisAlignment.spaceBetween,
          children: [
            Row(children: [
              Icon(icon, color: AppColors.brand, size: 20),
              const SizedBox(width: 6),
              Expanded(child: Text(label, style: const TextStyle(
                fontFamily: 'ReemKufi', fontSize: 13, color: AppColors.inkMuted,
              ))),
            ]),
            Text(value, style: const TextStyle(
              fontFamily: 'ReemKufi', fontSize: 19, fontWeight: FontWeight.w700,
            )),
          ],
        ),
      ),
    );
  }
}
