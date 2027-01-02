import 'package:flutter/material.dart';
import 'package:go_router/go_router.dart';
import 'package:supabase_flutter/supabase_flutter.dart';

import '../../data/api/demo_stock_api.dart';
import '../../data/api/stock_api.dart';
import '../../features/auth/login_page.dart';
import '../../features/dashboard/dashboard_page.dart';
import '../../features/shell/app_shell.dart';
import '../../features/stock/stock_pages.dart';
import '../config/env.dart';
import '../session/app_session.dart';

/// مسارات التطبيق. كل المسارات محمية بجلسة صالحة ما عدا شاشة الدخول:
/// جلسة Supabase في الوضع الحقيقي، أو الدخول التجريبي في الوضع المحلي.
abstract final class AppRouter {
  static final StockApi api = Env.isDemo
      ? DemoStockApi()
      : SupabaseStockApi(Supabase.instance.client);

  static final GoRouter router = GoRouter(
    initialLocation: '/dashboard',
    redirect: (context, state) {
      final signedIn = AppSession.isSignedIn;
      final onLogin = state.matchedLocation == '/login';
      if (!signedIn && !onLogin) return '/login';
      if (signedIn && onLogin) return '/dashboard';
      return null;
    },
    routes: [
      GoRoute(
        path: '/login',
        builder: (context, state) => LoginPage(api: api),
      ),
      StatefulShellRoute.indexedStack(
        builder: (context, state, navigationShell) =>
            AppShell(navigationShell: navigationShell),
        branches: [
          StatefulShellBranch(
            routes: [
              GoRoute(
                path: '/dashboard',
                builder: (context, state) => DashboardPage(api: api),
              ),
            ],
          ),
          StatefulShellBranch(
            routes: [
              GoRoute(
                path: '/lists',
                builder: (context, state) => ListsPage(api: api),
              ),
            ],
          ),
          StatefulShellBranch(
            routes: [
              GoRoute(
                path: '/receive',
                builder: (context, state) => ReceivePage(api: api),
              ),
            ],
          ),
          StatefulShellBranch(
            routes: [
              GoRoute(
                path: '/packaging',
                builder: (context, state) => PackagingPage(api: api),
              ),
            ],
          ),
          StatefulShellBranch(
            routes: [
              GoRoute(
                path: '/dispatch',
                builder: (context, state) => DispatchPage(api: api),
              ),
            ],
          ),
          StatefulShellBranch(
            routes: [
              GoRoute(
                path: '/summary',
                builder: (context, state) => SummaryPage(api: api),
              ),
            ],
          ),
        ],
      ),
    ],
    errorBuilder: (context, state) => Scaffold(
      appBar: AppBar(title: const Text('صفحة غير موجودة')),
      body: Center(
        child: FilledButton(
          onPressed: () => context.go('/dashboard'),
          child: const Text('العودة إلى لوحة التحكم'),
        ),
      ),
    ),
  );
}
