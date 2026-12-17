import 'package:flutter/material.dart';
import 'package:loki/core/theme/app_theme.dart';
import 'package:loki/features/weaknesses/domain/entities/weakness_progress.dart';

({String label, Color color, Color background}) weaknessStageStyle(
  AppColors c,
  WeaknessStage stage,
) {
  switch (stage) {
    case WeaknessStage.unlinked:
      return (
        label: 'Chưa gắn thói quen',
        color: c.textSecondary,
        background: c.surfaceMuted,
      );
    case WeaknessStage.starting:
      return (
        label: 'Khởi động',
        color: c.accentAmber,
        background: c.accentAmberSoft,
      );
    case WeaknessStage.improving:
      return (
        label: 'Đang cải thiện',
        color: c.primary,
        background: c.primarySoft,
      );
    case WeaknessStage.steady:
      final green = c.isDark
          ? const Color(0xFF4ADE80)
          : const Color(0xFF16A34A);
      return (
        label: 'Vững vàng',
        color: green,
        background: green.withValues(alpha: 0.14),
      );
    case WeaknessStage.mastered:
      return (label: 'Làm chủ', color: c.primary, background: c.primarySoft);
  }
}
