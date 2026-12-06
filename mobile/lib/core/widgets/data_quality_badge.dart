import 'package:flutter/material.dart';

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
    final colorScheme = Theme.of(context).colorScheme;

    final (icon, color) = switch (level) {
      DataQualityLevel.sufficient => (
        Icons.verified_outlined,
        colorScheme.primary,
      ),
      DataQualityLevel.partial => (
        Icons.info_outline,
        const Color(0xFF9A4D00),
      ),
      DataQualityLevel.insufficient => (
        Icons.warning_outlined,
        colorScheme.error,
      ),
    };

    return Container(
      padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 6),
      decoration: BoxDecoration(
        color: color.withValues(alpha: 0.10),
        borderRadius: BorderRadius.circular(10),
        border: Border.all(color: color.withValues(alpha: 0.25)),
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
