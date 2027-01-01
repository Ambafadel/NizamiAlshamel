/// استقراء إعدادات الاتصال من --dart-define، لا من ملفات الكود.
///
/// مثال:
///   flutter run --dart-define=SUPABASE_URL=https://... \
///               --dart-define=SUPABASE_ANON_KEY=...
///
/// لا تُضمّن مفتاح service_role في التطبيق أبداً؛ كل الكتابة تمرّ عبر RLS
/// وRPCs المصرّح بها في supabase/migrations/.
abstract final class Env {
  static const String supabaseUrl = String.fromEnvironment('SUPABASE_URL');
  static const String supabaseAnonKey = String.fromEnvironment('SUPABASE_ANON_KEY');

  static bool get isConfigured => supabaseUrl.isNotEmpty && supabaseAnonKey.isNotEmpty;

  /// يمنع تشغيل التطبيق باتصال صامت يؤدي إلى أخطاء مبهمة لاحقاً.
  static void assertConfigured() {
    if (!isConfigured) {
      throw StateError(
        'SUPABASE_URL / SUPABASE_ANON_KEY غير مضبوطين. '
        'مرّرهما عبر --dart-define أو راجع README.md.',
      );
    }
  }
}
