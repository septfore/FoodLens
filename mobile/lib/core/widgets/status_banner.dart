import 'package:flutter/material.dart';

import '../../config/theme.dart';
import '../../models/enums.dart';

/// Analiz durumunu (çelişki / iz uyarısı / belirsiz / çelişki bulunamadı)
/// hem tam genişlikli başlık hem de küçük rozet olarak gösterir.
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
    final style = _StatusStyle.fromStatus(status);
    final textTheme = Theme.of(context).textTheme;

    return Container(
      width: double.infinity,
      padding: const EdgeInsets.all(16),
      decoration: BoxDecoration(
        color: style.background,
        borderRadius: BorderRadius.circular(16),
        border: Border.all(
          color: style.foreground.withValues(alpha: 0.3),
        ),
      ),
      child: Row(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Icon(style.icon, color: style.foreground, size: 28),
          const SizedBox(width: 12),
          Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text(
                  status.labelTr,
                  style: textTheme.titleMedium?.copyWith(
                    color: style.foreground,
                    fontWeight: FontWeight.w700,
                  ),
                ),
                if (subtitle != null) ...[
                  const SizedBox(height: 4),
                  Text(
                    subtitle!,
                    style: textTheme.bodySmall?.copyWith(
                      color: style.foreground,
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
    final style = _StatusStyle.fromStatus(status);

    return Container(
      padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 4),
      decoration: BoxDecoration(
        color: style.background,
        borderRadius: BorderRadius.circular(20),
        border: Border.all(
          color: style.foreground.withValues(alpha: 0.25),
        ),
      ),
      child: Row(
        mainAxisSize: MainAxisSize.min,
        children: [
          Icon(style.icon, size: 14, color: style.foreground),
          const SizedBox(width: 4),
          Text(
            status.shortLabelTr,
            style: Theme.of(context).textTheme.labelSmall?.copyWith(
              color: style.foreground,
              fontWeight: FontWeight.w600,
            ),
          ),
        ],
      ),
    );
  }
}

class _StatusStyle {
  const _StatusStyle({
    required this.foreground,
    required this.background,
    required this.icon,
  });

  final Color foreground;
  final Color background;
  final IconData icon;

  factory _StatusStyle.fromStatus(AnalysisStatus status) {
    return switch (status) {
      AnalysisStatus.conflict => const _StatusStyle(
        foreground: AppTheme.conflictForeground,
        background: AppTheme.conflictBackground,
        icon: Icons.warning_amber_rounded,
      ),
      AnalysisStatus.traceWarning => const _StatusStyle(
        foreground: AppTheme.traceForeground,
        background: AppTheme.traceBackground,
        icon: Icons.report_problem_outlined,
      ),
      AnalysisStatus.uncertain => const _StatusStyle(
        foreground: AppTheme.uncertainForeground,
        background: AppTheme.uncertainBackground,
        icon: Icons.help_outline_rounded,
      ),
      AnalysisStatus.noConflictFound => const _StatusStyle(
        foreground: AppTheme.noConflictForeground,
        background: AppTheme.noConflictBackground,
        icon: Icons.fact_check_outlined,
      ),
    };
  }
}
