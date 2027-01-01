import 'package:flutter/services.dart';
import 'package:intl/intl.dart';

/// مُنسِّق إدخال الأرقام العربي، يطابق `parse_qty()` في PostgreSQL:
/// - يقبل الأرقام العربية (`٠-٩`) والإنجليزية (`0-9`)؛
/// - يقبل الفاصلة العشرية `٫` أو `.` أو `,` والآلاف `٬` أو `,`؛
/// - يرفض الحروف والرموز الأخرى قبل أن تصل إلى الخادم.
///
/// يُرسل دائماً نصاً خاماً لا `double` حتى لا تفقد دقة `numeric(18,3)`.
class ArabicNumberFormatter extends TextInputFormatter {
  ArabicNumberFormatter({this.allowDecimal = true, this.maxDecimals = 3});

  final bool allowDecimal;
  final int maxDecimals;

  static const _arabicDigits = '٠١٢٣٤٥٦٧٨٩';
  static const _latinDigits = '0123456789';

  /// يحوّل أي رقم عربي/إنجليزي إلى ASCII، ويوحّد الفاصلة العشرية.
  static String normalize(String input) {
    final buffer = StringBuffer();
    for (final rune in input.runes) {
      final ch = String.fromCharCode(rune);
      final ar = _arabicDigits.indexOf(ch);
      if (ar >= 0) {
        buffer.write(_latinDigits[ar]);
      } else if (ch == '٫') {
        buffer.write('.');
      } else if (ch == '٬' || ch == '،') {
        buffer.write(',');
      } else {
        buffer.write(ch);
      }
    }
    return buffer.toString();
  }

  /// القيمة المُرسلة إلى RPCs؛ تُعيد نصاً صالحاً لـ `numeric` أو null إذا كان فارغاً.
  static String? toNumericText(String input) {
    final s = normalize(input).replaceAll(',', '').trim();
    if (s.isEmpty) return null;
    final value = num.tryParse(s);
    return value == null ? null : value.toString();
  }

  @override
  TextEditingValue formatEditUpdate(
    TextEditingValue oldValue,
    TextEditingValue newValue,
  ) {
    var s = normalize(newValue.text).replaceAll(',', '');
    final allowed = RegExp(allowDecimal ? r'^\d*\.?\d*$' : r'^\d*$');
    if (!allowed.hasMatch(s)) return oldValue;

    if (allowDecimal && s.contains('.')) {
      final parts = s.split('.');
      if (parts.last.length > maxDecimals) return oldValue;
    }
    if (s == '.') s = '0.';

    // إعادة عرض الفواصل الآلافية للمستخدم مع الحفاظ على موضع المؤشر.
    final dotIndex = s.indexOf('.');
    final intPart = dotIndex < 0 ? s : s.substring(0, dotIndex);
    final frac = dotIndex < 0 ? '' : s.substring(dotIndex);
    final formatted = _group(intPart) + frac;
    final cursor = newValue.selection.baseOffset.clamp(0, formatted.length);
    return TextEditingValue(
      text: formatted,
      selection: TextSelection.collapsed(offset: cursor),
    );
  }

  static String _group(String digits) {
    final buf = StringBuffer();
    for (var i = 0; i < digits.length; i++) {
      if (i > 0 && (digits.length - i) % 3 == 0) buf.write('٬');
      buf.write(digits[i]);
    }
    return buf.toString();
  }
}

/// تنسيق العرض بالأرقام العربية مع دقة ثابتة تطابق الأوزان/المبالغ.
String formatKg(num value) =>
    '${NumberFormat('#,##0.000', 'ar').format(value)} كجم';

String formatMoney(num value, String currency) =>
    '${NumberFormat('#,##0.00', 'ar').format(value)} $currency';
