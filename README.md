# النظام المتكامل · NizamiAlshamel

نظام إدارة المخزون والمحاسبة لمؤسسة **عمار بافضل**. عربي بالكامل (RTL)، مبني على Flutter وPostgreSQL/Supabase.

## الهوية · Branding

- **الاسم:** النظام المتكامل
- **الأيقونة:** خلفية بيضاء مع ختم أحمر متشابك بخط طغرائي لعبارة «عمار بافضل»، مرسوم بمتجهات عربية مشكّلة (بلا اعتماد على خط الجهاز).
- **الألوان:** `#B42318` أحمر الختم، `#7A1410` للعمق، `#FFFFFF` للخلفية.
- **الخطوط:** `Amiri-Bold` للنصوص العربية و`ReemKufi` للعناوين (ترخيص SIL OFL 1.1 في `assets/fonts/`).
- **الأصول:** `assets/branding/icon_monogram.svg`، `wordmark.svg`، `app_icon.png`، `play_store_icon.png`، وأيقونات Android التكيّفية وiOS.
- لإعادة توليد الأصول من الخط: `pip install Pillow uharfbuzz freetype-py && python3 tools/build_branding.py`.

## هيكل التطبيق · App structure

```
lib/
  main.dart                       إقلاع Supabase + Directionality(rtl) + الثيم
  core/config/env.dart            إعدادات الاتصال عبر --dart-define
  core/theme/app_theme.dart       الهوية البصرية
  core/i18n/strings.dart          كل النصوص العربية
  core/i18n/number_input.dart     إدخال رقمي عربي يطابق parse_qty() في القاعدة
  core/motion/app_motion.dart     حركة 150–220 ms تحترم تقليل الحركة
  core/router/app_router.dart     مسارات محمية بجلسة Supabase + go_router
  data/api/stock_api.dart         RPCs الذرّية فقط، بلا كتابة مباشرة للأرصدة
  data/models/dashboard.dart      نماذج تطابق v_dashboard_kpi / v_alerts / v_stock_summary
  features/shell/app_shell.dart   تنقل متجاوب RTL (شريط جانبي / سفلي)
  features/auth/login_page.dart   OTP + بوابة البصمة (MethodChannel)
  features/dashboard/             مؤشرات وتنبيهات قابلة للنقر
  features/stock/                 القوائم، الاستلام، التغليف، الصرف، الخلاصه
android/.../auth/BiometricGate.kt  BiometricPrompt لنظام Android
```

> **حالة الهيكل (مكتملة):** نماذج إدخال السندات (استلام/تغليف/صرف) مرتبطة الآن بحفظ المسودات والاختيار من القوائم، مع ترحيل وربط تلقائي في كلٍّ من الوضع الحقيقي (Supabase RPCs) والوضع التجريبي المحلي. البناء الكامل (APK + Web) يتم آلياً عبر GitHub Actions عند كل دفع (انظر `.github/workflows/build.yml`)، فينشر Release جاهزاً للتنزيل المباشر.

## ⬇️ التنزيل · Download

أحدث نسخة جاهزة للتثبيت والتجربة الفورية:

- **Android (APK):** ‏[`NizamAlshamel-0.2.0.apk`](https://github.com/Ambafadel/NizamiAlshamel/releases/latest/download/NizamAlshamel-0.2.0.apk) — حمّله على هاتف Android وثبّته (قد يطلب الهاتف السماح بالتثبيت من مصادر خارجية).
- **Web (ZIP):** ‏[`NizamAlshamel-0.2.0-web.zip`](https://github.com/Ambafadel/NizamiAlshamel/releases/latest/download/NizamAlshamel-0.2.0-web.zip) — فكّه على أي خادم استاتيكي وافتح `index.html`.
- **صفحة كل الإصدارات:** https://github.com/Ambafadel/NizamiAlshamel/releases/latest

هذه النسخ بُنيت بوضع `DEMO_MODE=true`: **تعمل فور التثبيت دون أي خادم** — القوائم والسندات (حفظ مسودة ثم ترحيل) والمؤشرات والخلاصة كلها فعّالة محلياً، وبيانات التجربة محفوظة على الجهاز نفسه (تختفي بمسح بيانات التطبيق). الدخول: زر «الدخول المباشر (تجريبي)»، أو أي رمز تحقق من ٤ خانات فأكثر.

## تشغيل التطبيق · Running

```bash
# الوضع التجريبي المحلي (يعمل دون أي خادم — مناسب للتجربة والتنزيل)
flutter pub get
flutter run --dart-define=DEMO_MODE=true

# الوضع الحقيقي المربوط بـ Supabase
flutter run \
  --dart-define=SUPABASE_URL=https://<project>.supabase.co \
  --dart-define=SUPABASE_ANON_KEY=<anon-key>
```

بناء نسخ التنزيل يدوياً (نفس ما يفعله GitHub Actions):

```bash
flutter build apk --release --dart-define=DEMO_MODE=true   # build/app/outputs/flutter-apk/app-release.apk
flutter build web --release --dart-define=DEMO_MODE=true   # build/web
flutter test
```

لا تُضمّن `service_role` في التطبيق أبداً؛ كل عمليات الكتابة تمرّ عبر RPCs وRLS.

## قاعدة البيانات والاختبارات · Database & tests

تطبيق الترحيلات بترتيب الأسماء من `supabase/migrations/`، ثم:

```bash
DATABASE_URL=postgres://... ./scripts/test.sh
```

يشغّل السكربت 11 ترحيلاً، و13 قسماً لاختبارات الثوابت، و3 حالات رفض مؤجلة عند `commit`، واختبار تزامن لصرفين متزامنين. انظر [قرارات المعمارية](docs/adr/README.md) و[خريطة استيراد Excel](docs/migration/excel-mapping.md).
