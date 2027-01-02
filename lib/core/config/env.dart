/// استقراء إعدادات الاتصال من --dart-define، لا من ملفات الكود.
///
/// مثال:
///   flutter run --dart-define=SUPABASE_URL=https://... \
///               --dart-define=SUPABASE_ANON_KEY=...
///
/// الوضع التجريبي (Demo): إذا لم تُمرَّر مفاتيح Supabase، أو مُرِّر
/// `--dart-define=DEMO_MODE=true`، يعمل التطبيق كاملاً محلياً على الجهاز
/// (بيانات تجريبية محفوظة في التخزين المحلي) دون أي خادم. هذا ما يُبنى
/// به ملف الـAPK المنشور للتجربة والتنزيل المباشر.
///
/// لا تُضمّن مفتاح service_role في التطبيق أبداً؛ كل الكتابة تمرّ عبر RLS
/// وRPCs المصرّح بها في supabase/migrations/.
abstract final class Env {
  static const String supabaseUrl = String.fromEnvironment('SUPABASE_URL');
  static const String supabaseAnonKey =
      String.fromEnvironment('SUPABASE_ANON_KEY');

  /// فرض الوضع التجريبي صراحةً حتى لو وُجدت مفاتيح خادم في البناء.
  static const bool demoMode =
      bool.fromEnvironment('DEMO_MODE', defaultValue: false);

  static bool get isConfigured =>
      supabaseUrl.isNotEmpty && supabaseAnonKey.isNotEmpty;

  /// الوضع التجريبي مفعَّل عند الفرض الصريح أو عند غياب إعدادات الخادم.
  static bool get isDemo => demoMode || !isConfigured;

  /// يمنع تشغيل التطبيق باتصال صامت يؤدي إلى أخطاء مبهمة لاحقاً.
  /// (يُستدعى في المسار الحقيقي فقط؛ الوضع التجريبي لا يحتاج خادماً.)
  static void assertConfigured() {
    if (!isConfigured) {
      throw StateError(
        'SUPABASE_URL / SUPABASE_ANON_KEY غير مضبوطين. '
        'مرّرهما عبر --dart-define أو راجع README.md.',
      );
    }
  }
}
