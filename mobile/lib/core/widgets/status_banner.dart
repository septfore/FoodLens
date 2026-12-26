import 'package:flutter/material.dart';

import '../../config/theme.dart';
import '../../models/enums.dart';

/// Analiz durumunu (Alerjen tespit edildi / Dikkat & Belirsiz / Uygun)
/// Midnight Health renk sistemi, ikon ve açıklayıcı metinlerle gösterir.
class StatusBanner extends StatelessWidget {
  const StatusBanner({
    super.key,
    required this.status,
    this.subtitle,
  });

  final AnalysisStatus status;
  final String? subtitle;

  @override
  Widget build(BuildContext context) {
    final brightness = Theme.of(context).brightness;
    final colors = AppTheme.statusColors(brightness, status);
    final icon = _iconForStatus(status);
    final textTheme = Theme.of(context).textTheme;

    return Container(
      width: double.infinity,
      padding: const EdgeInsets.all(18),
      decoration: BoxDecoration(
        color: colors.background,
        borderRadius: BorderRadius.circular(20),
        border: Border.all(color: colors.border, width: 1.2),
      ),
      child: Row(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Container(
            padding: const EdgeInsets.all(10),
            decoration: BoxDecoration(
              color: colors.foreground.withValues(alpha: 0.16),
              borderRadius: BorderRadius.circular(14),
            ),
            child: Icon(icon, color: colors.foreground, size: 24),
          ),
          const SizedBox(width: 14),
          Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text(
                  status.shortLabelTr.toUpperCase(),
                  style: textTheme.labelSmall?.copyWith(
                    color: colors.foreground,
                    fontWeight: FontWeight.w700,
                    letterSpacing: 0.7,
                  ),
                ),
                const SizedBox(height: 3),
                Text(
                  status.labelTr,
                  style: textTheme.titleMedium?.copyWith(
                    color: Theme.of(context).colorScheme.onSurface,
                    fontWeight: FontWeight.w700,
                  ),
                ),
                if (subtitle != null) ...[
                  const SizedBox(height: 4),
                  Text(
                    subtitle!,
                    style: textTheme.bodySmall?.copyWith(
                      color: Theme.of(context).colorScheme.onSurfaceVariant,
                    ),
                  ),
                ],
              ],
            ),
          ),
        ],
      ),
    );
  }
}

/// Liste satırlarında kullanılmak üzere kısa durum etiketi.
class StatusChip extends StatelessWidget {
  const StatusChip({
    super.key,
    required this.status,
  });

  final AnalysisStatus status;

  @override
  Widget build(BuildContext context) {
    final brightness = Theme.of(context).brightness;
    final colors = AppTheme.statusColors(brightness, status);
    final icon = _iconForStatus(status);

    return Container(
      padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 5),
      decoration: BoxDecoration(
        color: colors.background,
        borderRadius: BorderRadius.circular(999),
        border: Border.all(color: colors.border),
      ),
      child: Row(
        mainAxisSize: MainAxisSize.min,
        children: [
          Icon(icon, size: 14, color: colors.foreground),
          const SizedBox(width: 5),
          Text(
            status.shortLabelTr,
            style: Theme.of(context).textTheme.labelSmall?.copyWith(
              color: colors.foreground,
              fontWeight: FontWeight.w600,
            ),
          ),
        ],
      ),
    );
  }
}

IconData _iconForStatus(AnalysisStatus status) {
  return switch (status) {
    AnalysisStatus.conflict => Icons.gpp_bad_outlined,
    AnalysisStatus.traceWarning => Icons.warning_amber_rounded,
    AnalysisStatus.uncertain => Icons.help_outline_rounded,
    AnalysisStatus.noConflictFound => Icons.verified_user_outlined,
  };
}
