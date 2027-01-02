import 'package:flutter/material.dart';
import 'package:flutter_svg/flutter_svg.dart';
import 'package:go_router/go_router.dart';

import '../../core/config/env.dart';
import '../../core/i18n/strings.dart';
import '../../core/session/app_session.dart';
import '../../core/theme/app_theme.dart';

class NavDestination {
  const NavDestination(this.route, this.label, this.icon, this.selectedIcon);

  final String route;
  final String label;
  final IconData icon;
  final IconData selectedIcon;
}

/// هيكل التنقل المتجاوب: شريط جانبي على الشاشات الكبيرة، وشريط سفلي على الهاتف.
/// RTL بالكامل؛ الختم يظهر في الترويسة.
class AppShell extends StatelessWidget {
  const AppShell({super.key, required this.navigationShell});

  final StatefulNavigationShell navigationShell;

  static const destinations = [
    NavDestination('/dashboard', S.dashboard, Icons.dashboard_outlined, Icons.dashboard),
    NavDestination('/lists', S.lists, Icons.inventory_2_outlined, Icons.inventory_2),
    NavDestination('/receive', S.receive, Icons.login_outlined, Icons.login),
    NavDestination('/packaging', S.packaging, Icons.inventory_outlined, Icons.inventory),
    NavDestination('/dispatch', S.dispatch, Icons.outbound_outlined, Icons.outbound),
    NavDestination('/summary', S.summary, Icons.table_chart_outlined, Icons.table_chart),
  ];

  void _go(int index) {
    navigationShell.goBranch(
      index,
      initialLocation: index == navigationShell.currentIndex,
    );
  }

  Future<void> _signOut(BuildContext context) async {
    await AppSession.signOut();
    if (context.mounted) context.go('/login');
  }

  @override
  Widget build(BuildContext context) {
    final wide = MediaQuery.sizeOf(context).width >= 900;
    final index = navigationShell.currentIndex;

    return Directionality(
      textDirection: TextDirection.rtl,
      child: Scaffold(
        appBar: AppBar(
          title: Row(
            mainAxisSize: MainAxisSize.min,
            children: [
              SvgPicture.asset('assets/branding/icon_monogram.svg', width: 34),
              const SizedBox(width: 10),
              Text(destinations[index < destinations.length ? index : 0].label),
            ],
          ),
          actions: [
            if (Env.isDemo)
              const Padding(
                padding: EdgeInsets.symmetric(horizontal: 6, vertical: 10),
                child: Chip(
                  label: Text(
                    S.demoModeChip,
                    style: TextStyle(fontSize: 12, color: AppColors.brandDark),
                  ),
                  backgroundColor: AppColors.brandTint,
                  side: BorderSide(color: AppColors.outline),
                  visualDensity: VisualDensity.compact,
                ),
              ),
            IconButton(
              tooltip: S.logout,
              icon: const Icon(Icons.logout_outlined),
              onPressed: () => _signOut(context),
            ),
          ],
        ),
        body: Row(
          children: [
            if (wide)
              NavigationRail(
                selectedIndex: index,
                onDestinationSelected: _go,
                labelType: NavigationRailLabelType.all,
                indicatorColor: AppColors.brandTint,
                selectedIconTheme: const IconThemeData(color: AppColors.brand),
                selectedLabelTextStyle: const TextStyle(
                  fontFamily: 'ReemKufi',
                  color: AppColors.brandDark,
                  fontWeight: FontWeight.w700,
                ),
                destinations: [
                  for (final d in destinations)
                    NavigationRailDestination(
                      icon: Icon(d.icon),
                      selectedIcon: Icon(d.selectedIcon),
                      label: Text(d.label),
                    ),
                ],
              ),
            Expanded(child: navigationShell),
          ],
        ),
        bottomNavigationBar: wide
            ? null
            : NavigationBar(
                selectedIndex: index,
                onDestinationSelected: _go,
                indicatorColor: AppColors.brandTint,
                destinations: [
                  for (final d in destinations)
                    NavigationDestination(
                      icon: Icon(d.icon),
                      selectedIcon: Icon(d.selectedIcon),
                      label: d.label,
                    ),
                ],
              ),
      ),
    );
  }
}
