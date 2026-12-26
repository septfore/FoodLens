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
      padding: const EdgeInsets.all(14),
      decoration: BoxDecoration(
        color: theme.colorScheme.surfaceContainerLow,
        borderRadius: BorderRadius.circular(16),
        border: Border.all(color: theme.colorScheme.outlineVariant),
      ),
      child: Row(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Icon(
            Icons.info_outline_rounded,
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
