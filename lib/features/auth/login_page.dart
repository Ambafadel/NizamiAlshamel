import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_svg/flutter_svg.dart';
import 'package:go_router/go_router.dart';
import 'package:supabase_flutter/supabase_flutter.dart';

import '../../core/config/env.dart';
import '../../core/i18n/strings.dart';
import '../../core/session/app_session.dart';
import '../../core/theme/app_theme.dart';
import '../../data/api/stock_api.dart';

/// قناة المنصة للبصمة الحيوية؛ تنفيذها في
/// android/app/src/main/java/.../auth/BiometricGate.kt
class BiometricGate {
  BiometricGate({MethodChannel? channel})
    : _channel = channel ?? const MethodChannel('nizam/biometric');

  final MethodChannel _channel;

  Future<bool> authenticate() async {
    try {
      final ok = await _channel.invokeMethod<bool>('authenticate');
      return ok ?? false;
    } on PlatformException {
      return false;
    } on MissingPluginException {
      return false;
    }
  }
}

/// تسجيل الدخول: OTP عبر Supabase Auth + خيار البصمة.
/// لا تُخزَّن أي كلمة مرور في التطبيق.
///
/// في الوضع التجريبي (بلا مفاتيح خادم) يُقبل الدخول المباشر التجريبي
/// وأي رمز تحقق من أربع خانات فأكثر؛ البيانات محلية أصلاً في هذا الوضع.
class LoginPage extends StatefulWidget {
  const LoginPage({super.key, required this.api});

  final StockApi api;

  @override
  State<LoginPage> createState() => _LoginPageState();
}

class _LoginPageState extends State<LoginPage> {
  final _phone = TextEditingController();
  final _otp = TextEditingController();
  final _biometric = BiometricGate();
  bool _otpSent = false;
  bool _busy = false;
  String? _error;

  @override
  void dispose() {
    _phone.dispose();
    _otp.dispose();
    super.dispose();
  }

  void _enterDemo() {
    AppSession.signInDemo();
    if (mounted) context.go('/dashboard');
  }

  Future<void> _sendOtp() async {
    final phone = _phone.text.trim();
    if (phone.isEmpty) {
      setState(() => _error = 'أدخل رقم الهاتف أولاً');
      return;
    }
    if (Env.isDemo) {
      setState(() {
        _otpSent = true;
        _error = null;
      });
      return;
    }
    setState(() {
      _busy = true;
      _error = null;
    });
    try {
      await Supabase.instance.client.auth.signInWithOtp(phone: phone);
      if (mounted) setState(() => _otpSent = true);
    } on AuthException catch (e) {
      if (mounted) setState(() => _error = e.message);
    } finally {
      if (mounted) setState(() => _busy = false);
    }
  }

  Future<void> _verifyOtp() async {
    final phone = _phone.text.trim();
    final code = _otp.text.trim();
    if (code.isEmpty) return;
    if (Env.isDemo) {
      if (code.length < 4) {
        setState(() => _error = 'رمز التحقق قصير؛ التجريبي يقبل ٤ خانات فأكثر');
        return;
      }
      _enterDemo();
      return;
    }
    setState(() {
      _busy = true;
      _error = null;
    });
    try {
      await Supabase.instance.client.auth.verifyOTP(
        phone: phone,
        token: code,
        type: OtpType.sms,
      );
      if (mounted) context.go('/dashboard');
    } on AuthException catch (e) {
      if (mounted) setState(() => _error = 'رمز التحقق غير صحيح أو منتهي');
    } finally {
      if (mounted) setState(() => _busy = false);
    }
  }

  Future<void> _biometricLogin() async {
    final ok = await _biometric.authenticate();
    if (!ok && mounted) {
      ScaffoldMessenger.of(
        context,
      ).showSnackBar(const SnackBar(content: Text(S.biometricUnavailable)));
      return;
    }
    // البصمة تفتح الجلسة المحلية فقط؛ لا تمنح صلاحية خادمية بلا OTP حديث.
    if (!mounted) return;
    if (Env.isDemo) {
      _enterDemo();
    } else if (Supabase.instance.client.auth.currentSession != null) {
      context.go('/dashboard');
    }
  }

  @override
  Widget build(BuildContext context) {
    return Directionality(
      textDirection: TextDirection.rtl,
      child: Scaffold(
        body: SafeArea(
          child: Center(
            child: SingleChildScrollView(
              padding: const EdgeInsets.all(24),
              child: ConstrainedBox(
                constraints: const BoxConstraints(maxWidth: 420),
                child: Column(
                  mainAxisSize: MainAxisSize.min,
                  children: [
                    SvgPicture.asset(
                      'assets/branding/icon_monogram.svg',
                      width: 112,
                    ),
                    const SizedBox(height: 16),
                    const Text(
                      S.appName,
                      style: TextStyle(
                        fontFamily: 'ReemKufi',
                        fontSize: 28,
                        fontWeight: FontWeight.w700,
                      ),
                    ),
                    const Text(
                      S.owner,
                      style: TextStyle(
                        fontFamily: 'Amiri',
                        fontSize: 17,
                        color: AppColors.brandDark,
                      ),
                    ),
                    if (Env.isDemo) ...[
                      const SizedBox(height: 10),
                      const Chip(
                        label: Text(
                          S.demoModeChip,
                          style: TextStyle(color: AppColors.brandDark),
                        ),
                        backgroundColor: AppColors.brandTint,
                        side: BorderSide(color: AppColors.outline),
                      ),
                    ],
                    const SizedBox(height: 32),
                    TextField(
                      controller: _phone,
                      keyboardType: TextInputType.phone,
                      textDirection: TextDirection.ltr,
                      enabled: !_otpSent && !_busy,
                      decoration: const InputDecoration(
                        labelText: S.phoneNumber,
                        prefixIcon: Icon(Icons.phone_outlined),
                      ),
                    ),
                    if (_otpSent) ...[
                      const SizedBox(height: 12),
                      TextField(
                        controller: _otp,
                        keyboardType: TextInputType.number,
                        textDirection: TextDirection.ltr,
                        maxLength: 6,
                        decoration: InputDecoration(
                          labelText: S.otpCode,
                          hintText: Env.isDemo ? S.demoOtpHint : null,
                          prefixIcon: const Icon(Icons.sms_outlined),
                        ),
                      ),
                    ],
                    if (_error != null) ...[
                      const SizedBox(height: 12),
                      Text(
                        _error!,
                        style: const TextStyle(color: AppColors.danger),
                      ),
                    ],
                    const SizedBox(height: 20),
                    FilledButton(
                      onPressed: _busy
                          ? null
                          : (_otpSent ? _verifyOtp : _sendOtp),
                      child: Text(
                        _busy
                            ? 'جاري التنفيذ…'
                            : (_otpSent ? S.verify : S.sendOtp),
                      ),
                    ),
                    const SizedBox(height: 12),
                    OutlinedButton.icon(
                      onPressed: _busy ? null : _biometricLogin,
                      icon: const Icon(Icons.fingerprint),
                      label: const Text(S.useBiometric),
                    ),
                    if (Env.isDemo) ...[
                      const SizedBox(height: 12),
                      TextButton.icon(
                        onPressed: _busy ? null : _enterDemo,
                        icon: const Icon(Icons.play_circle_outline),
                        label: const Text(S.demoLogin),
                      ),
                      const Padding(
                        padding: EdgeInsets.only(top: 8),
                        child: Text(
                          S.demoBanner,
                          textAlign: TextAlign.center,
                          style: TextStyle(
                            fontSize: 13,
                            color: AppColors.inkMuted,
                          ),
                        ),
                      ),
                    ],
                  ],
                ),
              ),
            ),
          ),
        ),
      ),
    );
  }
}
