import 'package:flutter/material.dart';

import '../../../core/i18n/strings.dart';
import '../../../core/theme/app_theme.dart';

/// الحالة لا تُعرض باللون وحده: أيقونة + نص دائماً (متطلب الوصول).
class StatusChip extends StatelessWidget {
  const StatusChip({
    super.key,
    required this.label,
    required this.icon,
    required this.color,
  });

  factory StatusChip.fromSeverity(String severity) {
    switch (severity) {
      case 'danger':
      case 'critical':
        return const StatusChip(label: 'حرج', icon: Icons.error_outline, color: AppColors.danger);
      case 'warning':
        return const StatusChip(label: 'تنبيه', icon: Icons.warning_amber_outlined, color: AppColors.warning);
      case 'success':
        return const StatusChip(label: 'سليم', icon: Icons.check_circle_outline, color: AppColors.success);
      default:
        return const StatusChip(label: 'معلومة', icon: Icons.info_outline, color: AppColors.info);
    }
  }

  factory StatusChip.fromBondStatus(String status) {
    switch (status) {
      case 'approved':
        return const StatusChip(label: S.statusApproved, icon: Icons.fact_check_outlined, color: AppColors.info);
      case 'posted':
        return const StatusChip(label: S.statusPosted, icon: Icons.check_circle_outline, color: AppColors.success);
      case 'locked':
        return const StatusChip(label: S.statusLocked, icon: Icons.lock_outline, color: AppColors.inkMuted);
      case 'reversed':
        return const StatusChip(label: S.statusReversed, icon: Icons.undo_outlined, color: AppColors.warning);
      default:
        return const StatusChip(label: S.statusDraft, icon: Icons.edit_note_outlined, color: AppColors.inkMuted);
    }
  }

  factory StatusChip.fromPackagingState(String state) {
    switch (state) {
      case 'full':
        return const StatusChip(label: S.packFull, icon: Icons.check_circle_outline, color: AppColors.success);
      case 'partial':
        return const StatusChip(label: S.packPartial, icon: Icons.hourglass_top_outlined, color: AppColors.warning);
      default:
        return const StatusChip(label: S.packNone, icon: Icons.radio_button_unchecked, color: AppColors.inkMuted);
    }
  }

  final String label;
  final IconData icon;
  final Color color;

  @override
  Widget build(BuildContext context) {
    return Container(
      padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 6),
      decoration: BoxDecoration(
        color: color.withValues(alpha: 0.10),
        borderRadius: BorderRadius.circular(999),
        border: Border.all(color: color.withValues(alpha: 0.30)),
      ),
      child: Row(
        mainAxisSize: MainAxisSize.min,
        children: [
          Icon(icon, size: 16, color: color),
          const SizedBox(width: 5),
          Text(label, style: TextStyle(
            fontFamily: 'ReemKufi', fontSize: 12, fontWeight: FontWeight.w600, color: color,
          )),
        ],
      ),
    );
  }
}
