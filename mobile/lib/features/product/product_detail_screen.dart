import 'package:flutter/material.dart';
import 'package:provider/provider.dart';

import '../../config/router.dart';
import '../../core/api_exception.dart';
import '../../core/widgets/data_quality_badge.dart';
import '../../core/widgets/disclaimer_card.dart';
import '../../core/widgets/source_chip.dart';
import '../../models/alternative.dart';
import '../../models/analysis_result.dart';
import '../../models/compare_result.dart';
import '../../models/enums.dart';
import '../../models/product.dart';
import '../../repositories/analysis_repository.dart';
import '../alternatives/alternatives_screen.dart';
import '../compare/compare_products_screen.dart';
import '../history/history_view_model.dart';
import '../label_input/label_input_screen.dart';
import '../profile/profile_view_model.dart';
import 'contribute_product_screen.dart';

/// Backend / Open Food Facts üzerinden gelen canlı ürün verisini gösterir ve
/// kullanıcının yerel profiline göre deterministik analizi başlatır.
class ProductDetailScreen extends StatefulWidget {
  const ProductDetailScreen({
    super.key,
    required this.product,
  });

  final Product product;

  @override
  State<ProductDetailScreen> createState() => _ProductDetailScreenState();
}

class _ProductDetailScreenState extends State<ProductDetailScreen> {
  bool _isAnalyzing = false;

  Future<void> _analyzeForMyProfile() async {
    setState(() => _isAnalyzing = true);
    try {
      final restrictions = context.read<ProfileViewModel>().restrictions;
      final repo = context.read<AnalysisRepository>();
      final result = await repo.analyzeBarcode(
        barcode: widget.product.barcode,
        restrictions: restrictions,
      );
      if (!mounted) return;
      await context.read<HistoryViewModel>().addAnalysis(result);
      if (!mounted) return;
      await Navigator.of(context).pushNamed(
        AppRoutes.analysis,
        arguments: result,
      );
    } on ApiException catch (e) {
      if (!mounted) return;
      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(content: Text(e.message)),
      );
    } catch (_) {
      if (!mounted) return;
      ScaffoldMessenger.of(context).showSnackBar(
        const SnackBar(
          content: Text('Analiz başlatılırken beklenmeyen bir hata oluştu.'),
        ),
      );
    } finally {
      if (mounted) {
        setState(() => _isAnalyzing = false);
      }
    }
  }

  @override
  Widget build(BuildContext context) {
    final product = widget.product;
    final theme = Theme.of(context);
    final qtyText = product.quantity?.displayText;
    final restrictionCount = context
        .watch<ProfileViewModel>()
        .restrictions
        .length;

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
                      if (product.productGroupKey != null)
                        Chip(
                          visualDensity: VisualDensity.compact,
                          avatar: const Icon(Icons.storefront_outlined, size: 16),
                          label: Text(
                            ProductGroupOption.findByKey(
                                  product.productGroupKey,
                                )?.nameTr ??
                                product.productGroupKey!,
                          ),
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

          // 2. Kişiselleştirilmiş analiz düğmesi (Aşama 5 deterministik kural motoru)
          SizedBox(
            width: double.infinity,
            child: FilledButton.icon(
              onPressed: _isAnalyzing ? null : _analyzeForMyProfile,
              icon: _isAnalyzing
                  ? const SizedBox(
                      width: 18,
                      height: 18,
                      child: CircularProgressIndicator(strokeWidth: 2),
                    )
                  : const Icon(Icons.analytics_outlined),
              label: Text(
                _isAnalyzing
                    ? 'Profilinize göre analiz ediliyor...'
                    : 'Profilime Göre Analiz Et ($restrictionCount kısıtlama)',
              ),
            ),
          ),
          const SizedBox(height: 16),

          // 3. İçerik listesi (yoksa açık uyarı + etiket girişi yönlendirmesi)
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
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text(
                      'Bu ürün için doğrulanmış ölçü birimine sahip besin değeri '
                      'verisi bulunmuyor.',
                      style: theme.textTheme.bodyMedium?.copyWith(
                        color: theme.colorScheme.onSurfaceVariant,
                      ),
                    ),
                    const SizedBox(height: 10),
                    FilledButton.tonalIcon(
                      onPressed: () => Navigator.of(context).pushNamed(
                        AppRoutes.contributeProduct,
                        arguments: ContributeProductArgs.fromProduct(product),
                      ),
                      icon: const Icon(Icons.add_circle_outline, size: 18),
                      label: const Text('Eksik Besin Verisini Tamamla'),
                    ),
                  ],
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
          const SizedBox(height: 8),

          Row(
            children: [
              Expanded(
                child: OutlinedButton.icon(
                  onPressed: () => Navigator.of(context).pushNamed(
                    AppRoutes.alternatives,
                    arguments: AlternativesArgs(
                      barcode: product.barcode,
                      productName: product.name,
                      categoryTag: product.categoryTag,
                      productGroupKey: product.productGroupKey,
                      targetNutrition: product.nutrition.firstOrNull,
                      targetIngredientsText: product.ingredientsText,
                    ),
                  ),
                  icon: const Icon(Icons.compare_arrows, size: 18),
                  label: Text(
                    product.productGroupKey != null
                        ? 'Marka Kıyasla'
                        : 'Alternatifler',
                  ),
                ),
              ),
              const SizedBox(width: 10),
              Expanded(
                child: OutlinedButton.icon(
                  onPressed: () => Navigator.of(context).pushNamed(
                    AppRoutes.contributeProduct,
                    arguments: ContributeProductArgs.fromProduct(product),
                  ),
                  icon: const Icon(Icons.edit_note_outlined, size: 18),
                  label: const Text('Veriyi Düzenle'),
                ),
              ),
            ],
          ),
          const SizedBox(height: 8),
          SizedBox(
            width: double.infinity,
            child: OutlinedButton.icon(
              onPressed: () => Navigator.of(context).pushNamed(
                AppRoutes.compare,
                arguments: CompareProductsArgs(
                  initialProductA: CompareItemInput.fromProduct(product),
                ),
              ),
              icon: const Icon(Icons.view_column_outlined, size: 18),
              label: const Text('Başka Bir Ürünle Yan Yana Kıyasla'),
            ),
          ),
          const SizedBox(height: 12),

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
