import 'package:supabase_flutter/supabase_flutter.dart';

import '../config/env.dart';

/// حالة جلسة التطبيق في الوضعين:
///
/// - الحقيقي: جلسة Supabase Auth الحالية (OTP بالهاتف).
/// - التجريبي: عَلَم محلي بسيط؛ الدخول التجريبي لا يمنح أي صلاحية خادمية،
///   ويعمل فقط لأن كل البيانات محلية أصلاً في هذا الوضع.
abstract final class AppSession {
  static bool _demoSignedIn = false;

  static bool get isSignedIn {
    if (Env.isDemo) return _demoSignedIn;
    return Supabase.instance.client.auth.currentSession != null;
  }

  static void signInDemo() => _demoSignedIn = true;

  static Future<void> signOut() async {
    if (Env.isDemo) {
      _demoSignedIn = false;
      return;
    }
    await Supabase.instance.client.auth.signOut();
  }
}
