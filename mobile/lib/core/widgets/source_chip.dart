import 'package:flutter/material.dart';

import '../../models/analysis_result.dart';

/// Verinin kaynağını (ör. Open Food Facts) ve doğrulama durumunu açıkça gösterir.
class SourceChip extends StatelessWidget {
  const SourceChip({
    super.key,
    required this.source,
  });

  final ProductSource source;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final verificationText = source.isVerified ? 'Doğrulanmış' : 'Doğrulanmamış';

    return Container(
      padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 6),
      decoration: BoxDecoration(
        color: theme.colorScheme.surfaceContainerHighest,
        borderRadius: BorderRadius.circular(10),
      ),
      child: Row(
        mainAxisSize: MainAxisSize.min,
        children: [
          Icon(
            source.isVerified ? Icons.check_circle_outline : Icons.public,
            size: 15,
            color: theme.colorScheme.onSurfaceVariant,
          ),
          const SizedBox(width: 6),
          Flexible(
            child: Text(
              'Kaynak: ${source.labelTr} · $verificationText',
              style: theme.textTheme.labelSmall?.copyWith(
                color: theme.colorScheme.onSurfaceVariant,
                fontWeight: FontWeight.w600,
              ),
            ),
          ),
        ],
      ),
    );
  }
}
