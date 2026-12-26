import 'package:flutter/material.dart';

import '../../config/theme.dart';
import '../../models/enums.dart';

/// Ürün verisinin yeterlilik düzeyini (yeterli / kısmi / yetersiz) gösterir.
class DataQualityBadge extends StatelessWidget {
  const DataQualityBadge({
    super.key,
    required this.prefix,
    required this.level,
  });

  final String prefix;
  final DataQualityLevel level;

  @override
  Widget build(BuildContext context) {
    final (icon, color) = switch (level) {
      DataQualityLevel.sufficient => (
        Icons.verified_outlined,
        AppTheme.accentFor(context),
      ),
      DataQualityLevel.partial => (
        Icons.info_outline,
        AppTheme.warningFor(context),
      ),
      DataQualityLevel.insufficient => (
        Icons.warning_amber_rounded,
        AppTheme.dangerFor(context),
      ),
    };

    return Container(
      padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 6),
      decoration: BoxDecoration(
        color: color.withValues(alpha: 0.12),
        borderRadius: BorderRadius.circular(999),
        border: Border.all(color: color.withValues(alpha: 0.30)),
      ),
      child: Row(
        mainAxisSize: MainAxisSize.min,
        children: [
          Icon(icon, size: 15, color: color),
          const SizedBox(width: 6),
          Text(
            '$prefix: ${level.labelTr}',
            style: Theme.of(context).textTheme.labelSmall?.copyWith(
              color: color,
              fontWeight: FontWeight.w600,
            ),
          ),
        ],
      ),
    );
  }
}
