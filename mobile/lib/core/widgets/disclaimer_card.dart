import 'package:flutter/material.dart';

/// Tıbbi teşhis/tedavi sunulmadığını ve ambalajın kontrol edilmesi gerektiğini
/// hatırlatan sabit uyarı kartı.
class DisclaimerCard extends StatelessWidget {
  const DisclaimerCard({
    super.key,
    this.text =
        'Bu değerlendirme ürün etiketi verisine dayanır, tıbbi teşhis veya '
        'tedavi önerisi değildir. Tüketmeden önce ürün ambalajını her zaman '
        'kontrol edin.',
  });

  final String text;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);

    return Container(
      width: double.infinity,
      padding: const EdgeInsets.all(12),
      decoration: BoxDecoration(
        color: theme.colorScheme.surfaceContainerHighest.withValues(alpha: 0.6),
        borderRadius: BorderRadius.circular(12),
      ),
      child: Row(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Icon(
            Icons.info_outline,
            size: 18,
            color: theme.colorScheme.onSurfaceVariant,
          ),
          const SizedBox(width: 10),
          Expanded(
            child: Text(
              text,
              style: theme.textTheme.bodySmall?.copyWith(
                color: theme.colorScheme.onSurfaceVariant,
              ),
            ),
          ),
        ],
      ),
    );
  }
}
