/// كل النصوص العربية في موضع واحد: RTL كامل، بلا نصوص إنجليزية في الواجهة.
abstract final class S {
  static const String appName = 'النظام المتكامل';
  static const String owner = 'عمار بافضل';
  static const String tagline = 'إدارة المخزون والحسابات';

  // التنقل
  static const String dashboard = 'لوحة التحكم';
  static const String lists = 'القوائم';
  static const String receive = 'الاستلام';
  static const String packaging = 'التغليف';
  static const String dispatch = 'الصرف';
  static const String summary = 'الخلاصه';
  static const String reports = 'التقارير';
  static const String settings = 'الإعدادات';
  static const String logout = 'تسجيل الخروج';

  // لوحة التحكم
  static const String receivedToday = 'إجمالي بضاعة اليوم';
  static const String monthGoods = 'استلام الشهر';
  static const String packedToday = 'المغلف اليوم';
  static const String dispatchedToday = 'المصروف اليوم';
  static const String alerts = 'التنبيهات';
  static const String noAlerts = 'لا توجد تنبيهات';
  static const String viewDetails = 'عرض التفاصيل';

  // الحالات — دائماً أيقونة + نص، لا لون فقط
  static const String statusDraft = 'مسودة';
  static const String statusApproved = 'معتمد';
  static const String statusPosted = 'مرحَّل';
  static const String statusLocked = 'مقفل';
  static const String statusReversed = 'معكوس';
  static const String packFull = 'مغلف بالكامل ✅';
  static const String packPartial = 'مغلف جزئياً ⏳';
  static const String packNone = 'غير مغلف ○';

  // الحقول
  static const String item = 'الصنف';
  static const String size = 'المقاس';
  static const String packageName = 'العبوة';
  static const String quantityKg = 'الكمية (كجم)';
  static const String unitPrice = 'سعر الوحدة';
  static const String currency = 'العملة';
  static const String supplier = 'المورد';
  static const String destination = 'جهة الصرف';
  static const String businessDate = 'تاريخ العمل';
  static const String note = 'ملاحظة';
  static const String saveDraft = 'حفظ مسودة';
  static const String approve = 'اعتماد';
  static const String post = 'ترحيل';
  static const String reverse = 'عكس السند';
  static const String autoLink = 'ربط تلقائي بالاستلامات';
  static const String maxReceiveLinksHint = 'حتى ٥ سندات استلام لكل سند تغليف';

  // الدخول
  static const String loginTitle = 'تسجيل الدخول';
  static const String phoneNumber = 'رقم الهاتف';
  static const String sendOtp = 'إرسال رمز التحقق';
  static const String otpCode = 'رمز التحقق';
  static const String verify = 'تحقق';
  static const String useBiometric = 'الدخول بالبصمة';
  static const String biometricUnavailable = 'البصمة غير متاحة على هذا الجهاز';
  static const String offlineBanner = 'لا يوجد اتصال — العرض للقراءة فقط';

  // الوضع التجريبي والتنزيل
  static const String demoBanner =
      'الوضع التجريبي: تعمل بيانات محلية على هذا الجهاز فقط، '
      'وستُرحَّل إلى الخادم عند ربط Supabase.';
  static const String demoModeChip = 'تجريبي';
  static const String demoLogin = 'الدخول المباشر (تجريبي)';
  static const String demoOtpHint = 'للتجربة: أدخل أي رمز من ٤ خانات فأكثر';

  // القوائم والسندات
  static const String addEntry = 'إضافة';
  static const String code = 'الرمز';
  static const String nameAr = 'الاسم العربي';
  static const String recentBonds = 'السندات الأخيرة';
  static const String noBonds = 'لا توجد سندات بعد — احفظ أول مسودة من النموذج أعلاه';
  static const String bondSaved = 'حُفظ السند';
  static const String bondPosted = 'تم ترحيل السند بنجاح';
  static const String linkedOk = 'تم الربط التلقائي بالاستلامات';
  static const String chooseFromList = 'اختر من القائمة';
  static const String customer = 'عميل';
  static const String destinationKind = 'جهة / وجهة تصدير';
}
