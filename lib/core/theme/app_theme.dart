import 'package:flutter/material.dart';

/// الهوية البصرية لـ «النظام المتكامل» — عمار بافضل.
/// الخلفية بيضاء، والختم الأحمر المتشابك هو علامة الإطلاق.
abstract final class AppColors {
  static const Color background = Color(0xFFFFFFFF);
  static const Color surface = Color(0xFFFBF9F8);
  static const Color surfaceAlt = Color(0xFFF4F0EE);
  static const Color ink = Color(0xFF241917);
  static const Color inkMuted = Color(0xFF6E5D59);
  static const Color brand = Color(0xFFB42318);
  static const Color brandDark = Color(0xFF7A1410);
  static const Color brandTint = Color(0xFFFDECEA);
  static const Color outline = Color(0xFFE5DCD9);

  /// الحالات لا تُفرَّق باللون وحده أبداً: كل حالة تقترن بأيقونة ونص (انظر StatusChip).
  static const Color success = Color(0xFF146C43);
  static const Color warning = Color(0xFFB45309);
  static const Color danger = Color(0xFFB42318);
  static const Color info = Color(0xFF1D4ED8);
}

abstract final class AppTheme {
  static ThemeData light() {
    final colorScheme = ColorScheme.fromSeed(
      seedColor: AppColors.brand,
      primary: AppColors.brand,
      onPrimary: Colors.white,
      surface: AppColors.surface,
      error: AppColors.danger,
      brightness: Brightness.light,
    );

    return ThemeData(
      useMaterial3: true,
      colorScheme: colorScheme,
      scaffoldBackgroundColor: AppColors.background,
      visualDensity: VisualDensity.comfortable,
      splashFactory: InkSparkle.splashFactory,
      appBarTheme: const AppBarTheme(
        backgroundColor: AppColors.background,
        foregroundColor: AppColors.ink,
        elevation: 0,
        scrolledUnderElevation: 0,
        surfaceTintColor: Colors.transparent,
        centerTitle: true,
        titleTextStyle: TextStyle(
          fontFamily: 'ReemKufi',
          fontSize: 20,
          fontWeight: FontWeight.w700,
          color: AppColors.ink,
        ),
      ),
      cardTheme: CardThemeData(
        color: AppColors.surface,
        elevation: 0,
        margin: EdgeInsets.zero,
        shape: RoundedRectangleBorder(
          borderRadius: BorderRadius.circular(16),
          side: const BorderSide(color: AppColors.outline),
        ),
      ),
      inputDecorationTheme: InputDecorationTheme(
        filled: true,
        fillColor: AppColors.surfaceAlt,
        contentPadding: const EdgeInsets.symmetric(horizontal: 16, vertical: 14),
        border: OutlineInputBorder(
          borderRadius: BorderRadius.circular(12),
          borderSide: const BorderSide(color: AppColors.outline),
        ),
        enabledBorder: OutlineInputBorder(
          borderRadius: BorderRadius.circular(12),
          borderSide: const BorderSide(color: AppColors.outline),
        ),
        focusedBorder: OutlineInputBorder(
          borderRadius: BorderRadius.circular(12),
          borderSide: const BorderSide(color: AppColors.brand, width: 1.5),
        ),
      ),
      filledButtonTheme: FilledButtonThemeData(
        style: FilledButton.styleFrom(
          backgroundColor: AppColors.brand,
          foregroundColor: Colors.white,
          minimumSize: const Size.fromHeight(52),
          shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(14)),
          textStyle: const TextStyle(fontFamily: 'ReemKufi', fontSize: 16),
        ),
      ),
      textTheme: const TextTheme(
        displaySmall: TextStyle(fontFamily: 'ReemKufi', fontWeight: FontWeight.w700, color: AppColors.ink),
        titleLarge: TextStyle(fontFamily: 'ReemKufi', fontWeight: FontWeight.w700, color: AppColors.ink),
        titleMedium: TextStyle(fontFamily: 'ReemKufi', fontWeight: FontWeight.w600, color: AppColors.ink),
        bodyLarge: TextStyle(fontFamily: 'Amiri', fontSize: 17, color: AppColors.ink),
        bodyMedium: TextStyle(fontFamily: 'Amiri', fontSize: 15, color: AppColors.ink),
        labelLarge: TextStyle(fontFamily: 'ReemKufi', fontWeight: FontWeight.w600),
      ),
    );
  }
}
