import 'package:flutter/material.dart';

/// حركة خفيفة ومتماسكة (150–250 ms) تحترم تفضيل تقليل الحركة.
abstract final class AppMotion {
  static const Duration fast = Duration(milliseconds: 150);
  static const Duration normal = Duration(milliseconds: 220);
  static const Curve easing = Curves.easeOutCubic;

  static Duration aware(BuildContext context) =>
      MediaQuery.maybeOf(context)?.disableAnimations ?? false
          ? Duration.zero
          : normal;

  static PageRouteBuilder<T> pageRoute<T>(BuildContext context, Widget page) {
    final duration = aware(context);
    return PageRouteBuilder<T>(
      transitionDuration: duration,
      reverseTransitionDuration: duration,
      pageBuilder: (_, __, ___) => page,
      transitionsBuilder: (context, animation, secondary, child) {
        if (duration == Duration.zero) return child;
        final curved = CurvedAnimation(parent: animation, curve: easing);
        // RTL: تدخل الصفحة من اليمين.
        return SlideTransition(
          position: Tween<Offset>(
            begin: const Offset(0.06, 0),
            end: Offset.zero,
          ).animate(curved),
          child: FadeTransition(opacity: curved, child: child),
        );
      },
    );
  }
}
