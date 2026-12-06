import 'package:flutter/material.dart';

import '../../config/router.dart';
import '../../core/widgets/data_quality_badge.dart';
import '../../core/widgets/disclaimer_card.dart';
import '../../core/widgets/source_chip.dart';
import '../../models/analysis_result.dart';
import '../../models/enums.dart';
import '../../models/product.dart';
import '../label_input/label_input_screen.dart';

/// Backend / Open Food Facts üzerinden gelen canlı ürün verisini gösterir.
///
/// Kişiselleştirilmiş kural motoru Aşama 5'te eklenecek; bu ekranda
/// ürünün veri kaynağı, doğrulama durumu, iki boyutlu veri yeterliliği,
/// içerik listesi, beyan edilen alerjenler ve birim ayrımı korunmuş besin
/// değerleri şeffaf biçimde sunulur.
class ProductDetailScreen extends StatelessWidget {
  const ProductDetailScreen({
    super.key,
    required this.product,
  });

  final Product product;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final qtyText = product.quantity?.displayText;

    return Scaffold(
      appBar: AppBar(title: const Text('Ürün Bilgisi')),
      body: ListView(
        padding: const EdgeInsets.fromLTRB(16, 8, 16, 28),
        children: [
          // 1. Ürün başlığı + kaynak + veri yeterliliği
          Card(
            child: Padding(
              padding: const EdgeInsets.all(14),
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Text(
                    product.name,
                    style: theme.textTheme.titleLarge?.copyWith(
                      fontWeight: FontWeight.w700,
                    ),
                  ),
                  const SizedBox(height: 4),
                  Text(
                    [
                      if (product.brand != null) product.brand!,
                      ?qtyText,
                      'Barkod: ${product.barcode}',
                    ].join(' · '),
                    style: theme.textTheme.bodySmall?.copyWith(
                      color: theme.colorScheme.onSurfaceVariant,
                    ),
                  ),
                  const SizedBox(height: 12),
                  Wrap(
                    spacing: 8,
                    runSpacing: 8,
                    children: [
                      SourceChip(source: product.source),
                      DataQualityBadge(
                        prefix: 'İçerik',
                        level: product.dataQuality.ingredients,
                      ),
                      DataQualityBadge(
                        prefix: 'Besin',
                        level: product.dataQuality.nutrition,
                      ),
                      if (product.cached)
                        Chip(
                          visualDensity: VisualDensity.compact,
                          avatar: const Icon(Icons.bolt, size: 16),
                          label: const Text('Önbellekten'),
                        ),
                    ],
                  ),
                  if (product.dataQuality.issues.isNotEmpty) ...[
                    const SizedBox(height: 12),
                    for (final issue in product.dataQuality.issues)
                      Padding(
                        padding: const EdgeInsets.only(top: 4),
                        child: Row(
                          crossAxisAlignment: CrossAxisAlignment.start,
                          children: [
                            Icon(
                              Icons.info_outline,
                              size: 16,
                              color: theme.colorScheme.onSurfaceVariant,
                            ),
                            const SizedBox(width: 6),
                            Expanded(
                              child: Text(
                                issue,
                                style: theme.textTheme.bodySmall?.copyWith(
                                  color: theme.colorScheme.onSurfaceVariant,
                                ),
                              ),
                            ),
                          ],
                        ),
                      ),
                  ],
                ],
              ),
            ),
          ),
          const SizedBox(height: 16),

          // 2. İçerik listesi (yoksa açık uyarı + etiket girişi yönlendirmesi)
          Text(
            'İçindekiler',
            style: theme.textTheme.titleMedium?.copyWith(
              fontWeight: FontWeight.w700,
            ),
          ),
          const SizedBox(height: 8),
          if (!product.hasIngredients)
            Card(
              child: Padding(
                padding: const EdgeInsets.all(14),
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Row(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        Icon(
                          Icons.warning_amber_rounded,
                          color: theme.colorScheme.error,
                        ),
                        const SizedBox(width: 10),
                        Expanded(
                          child: Text(
                            'Ürün bulundu ancak içerik listesi kayıtlı değil. '
                            'Veri eksikliği ürünün güvenli olduğu anlamına gelmez.',
                            style: theme.textTheme.bodyMedium,
                          ),
                        ),
                      ],
                    ),
                    const SizedBox(height: 12),
                    SizedBox(
                      width: double.infinity,
                      child: FilledButton.icon(
                        onPressed: () => Navigator.of(context).pushNamed(
                          AppRoutes.labelInput,
                          arguments: LabelInputArgs(
                            startInPhotoMode: true,
                            initialBarcode: product.barcode,
                            initialProductName: product.name,
                          ),
                        ),
                        icon: const Icon(Icons.photo_camera_outlined),
                        label: const Text('Etiketi Fotoğrafla / Manuel Gir'),
                      ),
                    ),
                  ],
                ),
              ),
            )
          else
            Card(
              child: Padding(
                padding: const EdgeInsets.all(14),
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    if (product.ingredientsLang != null)
                      Padding(
                        padding: const EdgeInsets.only(bottom: 8),
                        child: Text(
                          'Kayıt dili: ${_langLabel(product.ingredientsLang!)}',
                          style: theme.textTheme.labelSmall?.copyWith(
                            color: theme.colorScheme.onSurfaceVariant,
                          ),
                        ),
                      ),
                    Text(
                      product.ingredientsText!,
                      style: theme.textTheme.bodyMedium,
                    ),
                    const SizedBox(height: 12),
                    Text(
                      'Kişiselleştirilmiş alerjen ve kısıtlama analizi Aşama 5\'te '
                      'kural motoru eklendiğinde bu ekrandan başlatılacak.',
                      style: theme.textTheme.bodySmall?.copyWith(
                        color: theme.colorScheme.onSurfaceVariant,
                      ),
                    ),
                  ],
                ),
              ),
            ),
          const SizedBox(height: 16),

          // 3. Beyan edilen alerjenler ve çapraz bulaşma
          Text(
            'Beyan Edilen Alerjenler (Open Food Facts)',
            style: theme.textTheme.titleMedium?.copyWith(
              fontWeight: FontWeight.w700,
            ),
          ),
          const SizedBox(height: 8),
          Card(
            child: Padding(
              padding: const EdgeInsets.all(14),
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Text(
                    'İçerir beyanı:',
                    style: theme.textTheme.labelLarge?.copyWith(
                      fontWeight: FontWeight.w700,
                    ),
                  ),
                  const SizedBox(height: 6),
                  if (product.containsAllergens.isEmpty)
                    Text(
                      'Open Food Facts kaydında alerjen etiketi işaretlenmemiş. '
                      'Bu durum alerjen bulunmadığı anlamına gelmez; içerik listesini kontrol edin.',
                      style: theme.textTheme.bodySmall?.copyWith(
                        color: theme.colorScheme.onSurfaceVariant,
                      ),
                    )
                  else
                    Wrap(
                      spacing: 8,
                      runSpacing: 6,
                      children: [
                        for (final allergen in product.containsAllergens)
                          Chip(
                            visualDensity: VisualDensity.compact,
                            avatar: const Icon(Icons.warning_amber, size: 16),
                            label: Text(allergen.labelTr),
                          ),
                      ],
                    ),
                  const Divider(height: 22),
                  Text(
                    'Çapraz bulaşma / iz beyanı:',
                    style: theme.textTheme.labelLarge?.copyWith(
                      fontWeight: FontWeight.w700,
                    ),
                  ),
                  const SizedBox(height: 6),
                  if (product.traceAllergens.isEmpty)
                    Text(
                      'Open Food Facts kaydında çapraz bulaşma bilgisi bulunamadı. '
                      'Bilgi olmaması çapraz bulaşma riski olmadığı anlamına gelmez.',
                      style: theme.textTheme.bodySmall?.copyWith(
                        color: theme.colorScheme.onSurfaceVariant,
                      ),
                    )
                  else
                    Wrap(
                      spacing: 8,
                      runSpacing: 6,
                      children: [
                        for (final trace in product.traceAllergens)
                          Chip(
                            visualDensity: VisualDensity.compact,
                            avatar: const Icon(
                              Icons.report_problem_outlined,
                              size: 16,
                            ),
                            label: Text('${trace.labelTr} (iz)'),
                          ),
                      ],
                    ),
                ],
              ),
            ),
          ),
          const SizedBox(height: 16),

          // 4. Besin değerleri (her ölçü temeli ayrı kart/bölüm)
          Text(
            'Besin Değerleri',
            style: theme.textTheme.titleMedium?.copyWith(
              fontWeight: FontWeight.w700,
            ),
          ),
          const SizedBox(height: 8),
          if (product.nutrition.isEmpty)
            Card(
              child: Padding(
                padding: const EdgeInsets.all(14),
                child: Text(
                  'Bu ürün için doğrulanmış ölçü birimine sahip besin değeri '
                  'verisi bulunmuyor.',
                  style: theme.textTheme.bodyMedium?.copyWith(
                    color: theme.colorScheme.onSurfaceVariant,
                  ),
                ),
              ),
            )
          else
            for (final item in product.nutrition) ...[
              _NutritionTableCard(
                nutrition: item,
                scores: item.basis != NutritionBasis.perServing
                    ? product.scores
                    : null,
              ),
              const SizedBox(height: 10),
            ],
          const SizedBox(height: 6),

          // 5. Atıf ve tıbbi uyarı
          if (product.source.attribution != null) ...[
            Text(
              '${product.source.attribution}'
              '${product.source.lastUpdatedTr != null ? ' · Son güncelleme: ${product.source.lastUpdatedTr}' : ''}',
              style: theme.textTheme.bodySmall?.copyWith(
                color: theme.colorScheme.onSurfaceVariant,
              ),
            ),
            const SizedBox(height: 10),
          ],
          const DisclaimerCard(),
        ],
      ),
    );
  }

  String _langLabel(String code) => switch (code) {
    'tr' => 'Türkçe',
    'en' => 'İngilizce',
    _ => 'Belirtilmemiş',
  };
}

class _NutritionTableCard extends StatelessWidget {
  const _NutritionTableCard({
    required this.nutrition,
    this.scores,
  });

  final NutritionInfo nutrition;
  final ProductScores? scores;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final basisHeader = nutrition.basis == NutritionBasis.perServing &&
            nutrition.servingLabel != null
        ? '1 porsiyon (${nutrition.servingLabel})'
        : nutrition.basis.labelTr;

    final rows = <(String, String)>[
      if (nutrition.energyKcal != null)
        ('Enerji', '${nutrition.energyKcal!.toStringAsFixed(0)} kcal'),
      if (nutrition.fatG != null) ('Yağ', '${nutrition.fatG} g'),
      if (nutrition.saturatedFatG != null)
        ('Doymuş yağ', '${nutrition.saturatedFatG} g'),
      if (nutrition.carbohydratesG != null)
        ('Karbonhidrat', '${nutrition.carbohydratesG} g'),
      if (nutrition.sugarsG != null) ('Şeker', '${nutrition.sugarsG} g'),
      if (nutrition.fiberG != null) ('Lif', '${nutrition.fiberG} g'),
      if (nutrition.proteinG != null) ('Protein', '${nutrition.proteinG} g'),
      if (nutrition.saltG != null) ('Tuz', '${nutrition.saltG} g'),
    ];

    return Card(
      child: Padding(
        padding: const EdgeInsets.all(14),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Row(
              children: [
                Expanded(
                  child: Text(
                    'Ölçü temeli: $basisHeader',
                    style: theme.textTheme.labelLarge?.copyWith(
                      fontWeight: FontWeight.w700,
                    ),
                  ),
                ),
                if (scores?.nutriScoreGrade != null)
                  Padding(
                    padding: const EdgeInsets.only(right: 6),
                    child: Chip(
                      visualDensity: VisualDensity.compact,
                      label: Text('Nutri-Score ${scores!.nutriScoreGrade}'),
                    ),
                  ),
                if (scores?.novaGroup != null)
                  Chip(
                    visualDensity: VisualDensity.compact,
                    label: Text('NOVA ${scores!.novaGroup}'),
                  ),
              ],
            ),
            if (scores != null &&
                (scores!.nutriScoreGrade != null || scores!.novaGroup != null))
              Padding(
                padding: const EdgeInsets.only(top: 4),
                child: Text(
                  'Nutri-Score ve NOVA değerleri Open Food Facts kaynaklıdır.',
                  style: theme.textTheme.bodySmall?.copyWith(
                    color: theme.colorScheme.onSurfaceVariant,
                  ),
                ),
              ),
            const Divider(height: 18),
            for (final (label, value) in rows)
              Padding(
                padding: const EdgeInsets.symmetric(vertical: 4),
                child: Row(
                  mainAxisAlignment: MainAxisAlignment.spaceBetween,
                  children: [
                    Text(label, style: theme.textTheme.bodyMedium),
                    Text(
                      value,
                      style: theme.textTheme.bodyMedium?.copyWith(
                        fontWeight: FontWeight.w600,
                      ),
                    ),
                  ],
                ),
              ),
          ],
        ),
      ),
    );
  }
}
