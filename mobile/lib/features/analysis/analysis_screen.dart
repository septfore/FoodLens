import 'package:flutter/material.dart';
import 'package:provider/provider.dart';

import '../../config/router.dart';
import '../../config/theme.dart';
import '../../core/widgets/data_quality_badge.dart';
import '../../core/widgets/disclaimer_card.dart';
import '../../core/widgets/rename_analysis_dialog.dart';
import '../../core/widgets/source_chip.dart';
import '../../core/widgets/status_banner.dart';
import '../../models/analysis_result.dart';
import '../../models/compare_result.dart';
import '../../models/enums.dart';
import '../alternatives/alternatives_screen.dart';
import '../compare/compare_products_screen.dart';
import '../history/history_view_model.dart';
import '../product/contribute_product_screen.dart';

/// Tek bir ürün analizinin ayrıntılı sonuç ekranı.
///
/// Tasarım ilkeleri:
/// - "Güvenli" kelimesi asla kullanılmaz.
/// - Veri kaynağı, doğrulama durumu ve veri yeterliliği her zaman görünürdür.
/// - Çapraz bulaşma bilgisi yoksa bu eksiklik açıkça belirtilir.
/// - Bilinmeyen içerikler ayrı ve dikkat çekici biçimde gösterilir.
class AnalysisScreen extends StatelessWidget {
  const AnalysisScreen({
    super.key,
    required this.analysis,
  });

  final AnalysisResult analysis;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final historyVm = context.watch<HistoryViewModel>();
    final savedMatch = historyVm.findById(analysis.id);
    final current = savedMatch ?? analysis;
    final isSavedInHistory = savedMatch != null;

    return Scaffold(
      appBar: AppBar(
        title: const Text('Analiz Sonucu'),
        actions: [
          if (isSavedInHistory)
            IconButton(
              tooltip: 'Ürün adını düzenle',
              icon: const Icon(Icons.edit_outlined),
              onPressed: () =>
                  _showRenameDialog(context, historyVm, current),
            ),
          if (isSavedInHistory)
            IconButton(
              tooltip: 'Geçmişten sil',
              icon: const Icon(Icons.delete_outline),
              onPressed: () =>
                  _confirmDeleteFromHistory(context, historyVm, current),
            ),
        ],
      ),
      body: ListView(
        padding: const EdgeInsets.fromLTRB(20, 10, 20, 28),
        children: [
          // 1. Genel durum başlığı
          StatusBanner(
            status: current.overallStatus,
            subtitle: _statusSubtitle(current),
          ),
          const SizedBox(height: 16),

          // 2. Ürün başlığı, kaynak ve veri yeterliliği rozetleri
          Card(
            child: Padding(
              padding: const EdgeInsets.all(14),
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Text(
                    current.productName,
                    style: theme.textTheme.titleLarge?.copyWith(
                      fontWeight: FontWeight.w700,
                    ),
                  ),
                  if (analysis.brand != null || analysis.barcode != null) ...[
                    const SizedBox(height: 4),
                    Text(
                      [
                        if (analysis.brand != null) analysis.brand!,
                        if (analysis.barcode != null)
                          'Barkod: ${analysis.barcode}',
                      ].join(' · '),
                      style: theme.textTheme.bodySmall?.copyWith(
                        color: theme.colorScheme.onSurfaceVariant,
                      ),
                    ),
                  ],
                  const SizedBox(height: 12),
                  Wrap(
                    spacing: 8,
                    runSpacing: 8,
                    children: [
                      SourceChip(source: analysis.source),
                      DataQualityBadge(
                        prefix: 'İçerik',
                        level: analysis.ingredientQuality,
                      ),
                      DataQualityBadge(
                        prefix: 'Besin',
                        level: analysis.nutritionQuality,
                      ),
                    ],
                  ),
                  if (analysis.qualityIssues.isNotEmpty) ...[
                    const SizedBox(height: 12),
                    for (final issue in analysis.qualityIssues)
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

          // 3. Kişisel kısıtlama bulguları
          _SectionTitle(title: 'Kısıtlama Değerlendirmesi'),
          const SizedBox(height: 8),
          if (analysis.findings.isEmpty)
            Card(
              child: Padding(
                padding: const EdgeInsets.all(14),
                child: Text(
                  'Profilinizdeki kısıtlamalarla eşleşen bilinen bir içerik '
                  'bulunmadı. Etiket üzerindeki olası değişiklikler için '
                  'ambalajı kontrol edin.',
                  style: theme.textTheme.bodyMedium,
                ),
              ),
            )
          else
            for (final finding in analysis.findings) ...[
              _FindingCard(finding: finding),
              const SizedBox(height: 10),
            ],
          const SizedBox(height: 6),

          // 4. Çapraz bulaşma bilgisi (yoksa da mutlaka gösterilir)
          Card(
            child: Padding(
              padding: const EdgeInsets.all(14),
              child: Row(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Icon(
                    analysis.hasCrossContaminationInfo
                        ? Icons.report_problem_outlined
                        : Icons.help_outline,
                    color: theme.colorScheme.onSurfaceVariant,
                  ),
                  const SizedBox(width: 10),
                  Expanded(
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        Text(
                          'Çapraz Bulaşma / İz Bilgisi',
                          style: theme.textTheme.titleSmall?.copyWith(
                            fontWeight: FontWeight.w700,
                          ),
                        ),
                        const SizedBox(height: 4),
                        Text(
                          analysis.hasCrossContaminationInfo
                              ? (analysis.traceNoticeTr ??
                                  'Etiket üzerinde çapraz bulaşma beyanı bulundu.')
                              : 'Etiket üzerinde çapraz bulaşma bilgisi bulunamadı. '
                                  'Bilgi olmaması çapraz bulaşma riski olmadığı anlamına gelmez.',
                          style: theme.textTheme.bodySmall?.copyWith(
                            color: theme.colorScheme.onSurfaceVariant,
                          ),
                        ),
                      ],
                    ),
                  ),
                ],
              ),
            ),
          ),
          const SizedBox(height: 16),

          // 5. Tanınmayan içerikler (varsa belirgin uyarı)
          if (analysis.unknownIngredients.isNotEmpty) ...[
            _SectionTitle(title: 'Tanınmayan veya Belirsiz İçerikler'),
            const SizedBox(height: 8),
            Card(
              child: Padding(
                padding: const EdgeInsets.all(14),
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text(
                      'Aşağıdaki ifadeler doğrulanmış sözlüğümüzde kesin olarak '
                      'tanımlanamadı; otomatik olarak sorunsuz kabul edilmez:',
                      style: theme.textTheme.bodySmall?.copyWith(
                        color: theme.colorScheme.onSurfaceVariant,
                      ),
                    ),
                    const SizedBox(height: 8),
                    Wrap(
                      spacing: 8,
                      runSpacing: 8,
                      children: [
                        for (final item in analysis.unknownIngredients)
                          Chip(
                            avatar: const Icon(Icons.help_outline, size: 16),
                            label: Text(item),
                          ),
                      ],
                    ),
                  ],
                ),
              ),
            ),
            const SizedBox(height: 16),
          ],

          // 6. İçerik listesi
          _SectionTitle(
            title: 'İçerik Listesi (${analysis.ingredients.length})',
          ),
          const SizedBox(height: 8),
          Card(
            child: Column(
              children: [
                for (int i = 0; i < analysis.ingredients.length; i++) ...[
                  if (i > 0) const Divider(height: 1),
                  _IngredientTile(item: analysis.ingredients[i]),
                ],
              ],
            ),
          ),
          const SizedBox(height: 16),

          // 7. Besin değerleri ve genel göstergeler
          _SectionTitle(title: 'Besin Değerleri'),
          const SizedBox(height: 8),
          if (current.nutrition == null)
            Card(
              child: Padding(
                padding: const EdgeInsets.all(14),
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text(
                      'Bu ürün için besin değeri verisi bulunmuyor.',
                      style: theme.textTheme.bodyMedium?.copyWith(
                        color: theme.colorScheme.onSurfaceVariant,
                      ),
                    ),
                    const SizedBox(height: 10),
                    FilledButton.tonalIcon(
                      onPressed: () => Navigator.of(context).pushNamed(
                        AppRoutes.contributeProduct,
                        arguments: ContributeProductArgs(
                          barcode: current.barcode,
                          productName: current.productName,
                          brand: current.brand,
                          categoryTag: current.categoryTag,
                          productGroupKey: current.productGroupKey,
                          ingredientsText: current.ingredients
                              .map((i) => i.rawText)
                              .join(', '),
                        ),
                      ),
                      icon: const Icon(Icons.add_circle_outline, size: 18),
                      label: const Text('Eksik Besin / Ürün Verisini Ekle'),
                    ),
                  ],
                ),
              ),
            )
          else
            _NutritionCard(
              nutrition: current.nutrition!,
              nutriScoreGrade: current.nutriScoreGrade,
              novaGroup: current.novaGroup,
            ),
          const SizedBox(height: 16),

          // 8. Marka & alternatif ürün karşılaştırması
          FilledButton.tonalIcon(
            onPressed: () => Navigator.of(context).pushNamed(
              AppRoutes.alternatives,
              arguments: AlternativesArgs(
                barcode: current.barcode,
                productName: current.productName,
                categoryTag: current.categoryTag,
                productGroupKey: current.productGroupKey,
                targetNutrition: current.nutrition,
                targetIngredientsText: current.ingredients
                    .map((i) => i.rawText)
                    .join(', '),
              ),
            ),
            icon: const Icon(Icons.compare_arrows),
            label: Text(
              current.productGroupKey != null
                  ? 'Diğer Markalarla Karşılaştır'
                  : 'Marka / Alternatif Karşılaştır',
            ),
          ),
          const SizedBox(height: 8),
          OutlinedButton.icon(
            onPressed: () => Navigator.of(context).pushNamed(
              AppRoutes.compare,
              arguments: CompareProductsArgs(
                initialProductA: CompareItemInput.fromAnalysis(current),
              ),
            ),
            icon: const Icon(Icons.view_column_outlined, size: 18),
            label: const Text('Başka Bir Ürünle Yan Yana Kıyasla'),
          ),
          const SizedBox(height: 16),

          // 9. Atıf, yapay zekâ / kural sürümü, anlık görüntü zamanı ve tıbbi uyarı
          Text(
            'Kayıt zamanı: ${analysis.createdAtTr} · ${analysis.inputType.labelTr}',
            style: theme.textTheme.bodySmall?.copyWith(
              color: theme.colorScheme.onSurfaceVariant,
            ),
          ),
          const SizedBox(height: 4),
          if (analysis.aiInfo != null) ...[
            Text(
              analysis.aiInfo!.labelTr,
              style: theme.textTheme.bodySmall?.copyWith(
                color: theme.colorScheme.onSurfaceVariant,
              ),
            ),
            const SizedBox(height: 4),
          ],
          if (analysis.rulesVersion != null) ...[
            Text(
              'Deterministik kural motoru · Sözlük sürümü: ${analysis.rulesVersion}',
              style: theme.textTheme.bodySmall?.copyWith(
                color: theme.colorScheme.onSurfaceVariant,
              ),
            ),
            const SizedBox(height: 4),
          ],
          if (analysis.source.attribution != null) ...[
            Text(
              '${analysis.source.attribution}'
              '${analysis.source.lastUpdatedTr != null ? ' · Son güncelleme: ${analysis.source.lastUpdatedTr}' : ''}',
              style: theme.textTheme.bodySmall?.copyWith(
                color: theme.colorScheme.onSurfaceVariant,
              ),
            ),
            const SizedBox(height: 10),
          ],
          DisclaimerCard(text: analysis.disclaimerTr),
        ],
      ),
    );
  }

  Future<void> _showRenameDialog(
    BuildContext context,
    HistoryViewModel historyVm,
    AnalysisResult current,
  ) async {
    final updated = await showRenameAnalysisDialog(
      context,
      initialName: current.productName,
    );
    if (updated != null && updated.isNotEmpty) {
      await historyVm.renameById(current.id, updated);
    }
  }

  Future<void> _confirmDeleteFromHistory(
    BuildContext context,
    HistoryViewModel historyVm,
    AnalysisResult current,
  ) async {
    final confirmed = await showDialog<bool>(
      context: context,
      builder: (dialogContext) => AlertDialog(
        title: const Text('Analizi geçmişten sil?'),
        content: Text(
          '"${current.productName}" kaydı cihazdaki analiz geçmişinizden '
          'kaldırılacaktır.',
        ),
        actions: [
          TextButton(
            onPressed: () => Navigator.of(dialogContext).pop(false),
            child: const Text('Vazgeç'),
          ),
          FilledButton(
            style: FilledButton.styleFrom(
              backgroundColor: Theme.of(dialogContext).colorScheme.error,
            ),
            onPressed: () => Navigator.of(dialogContext).pop(true),
            child: const Text('Sil'),
          ),
        ],
      ),
    );
    if (confirmed != true) return;
    await historyVm.removeById(current.id);
    if (!context.mounted) return;
    Navigator.of(context).pop();
    ScaffoldMessenger.of(context).showSnackBar(
      SnackBar(content: Text('"${current.productName}" geçmişten silindi.')),
    );
  }

  String _statusSubtitle(AnalysisResult item) {
    return switch (item.overallStatus) {
      AnalysisStatus.conflict =>
        '${item.findings.length} kısıtlama bulgusu tespit edildi. Ayrıntıları aşağıda inceleyin.',
      AnalysisStatus.traceWarning =>
        'Doğrudan çelişen içerik bulunmadı ancak çapraz bulaşma / iz beyanı var.',
      AnalysisStatus.uncertain =>
        'Eksik veri veya kaynağı belirsiz içerik var. Veri eksikliği güvenli olduğu anlamına gelmez.',
      AnalysisStatus.noConflictFound =>
        'Yalnızca bilinen içerikler kontrol edildi; kesin güvenlik garantisi değildir.',
    };
  }
}

class _SectionTitle extends StatelessWidget {
  const _SectionTitle({required this.title});

  final String title;

  @override
  Widget build(BuildContext context) {
    return Row(
      children: [
        Container(
          width: 4,
          height: 18,
          decoration: BoxDecoration(
            color: AppTheme.accentFor(context),
            borderRadius: BorderRadius.circular(999),
          ),
        ),
        const SizedBox(width: 8),
        Expanded(
          child: Text(
            title,
            style: Theme.of(context).textTheme.titleMedium?.copyWith(
              fontWeight: FontWeight.w600,
            ),
          ),
        ),
      ],
    );
  }
}

class _FindingCard extends StatelessWidget {
  const _FindingCard({required this.finding});

  final RestrictionFinding finding;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);

    return Card(
      child: Padding(
        padding: const EdgeInsets.all(14),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Row(
              children: [
                Expanded(
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Text(
                        finding.restrictionNameTr,
                        style: theme.textTheme.titleSmall?.copyWith(
                          fontWeight: FontWeight.w700,
                        ),
                      ),
                      Text(
                        finding.kind.labelTr,
                        style: theme.textTheme.labelSmall?.copyWith(
                          color: theme.colorScheme.onSurfaceVariant,
                        ),
                      ),
                    ],
                  ),
                ),
                StatusChip(status: finding.status),
              ],
            ),
            const SizedBox(height: 10),
            for (final ev in finding.evidence)
              Padding(
                padding: const EdgeInsets.only(top: 4),
                child: Text(
                  '• "${ev.matchedText}" (${ev.sourceLabelTr} · ${ev.ruleLabelTr})',
                  style: theme.textTheme.bodySmall,
                ),
              ),
          ],
        ),
      ),
    );
  }
}

class _IngredientTile extends StatelessWidget {
  const _IngredientTile({required this.item});

  final IngredientItem item;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);

    return ListTile(
      leading: Icon(
        item.recognized ? Icons.label_outline : Icons.help_outline,
        color: item.recognized
            ? theme.colorScheme.primary
            : theme.colorScheme.error,
      ),
      title: Text(
        item.rawText,
        style: const TextStyle(fontWeight: FontWeight.w600),
      ),
      subtitle: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          if (item.functionCategoryTr != null)
            Text(
              item.isAiAssisted
                  ? '${item.functionCategoryTr!} · Yapay zekâ eşleştirmesi'
                  : item.functionCategoryTr!,
              style: theme.textTheme.labelSmall?.copyWith(
                color: item.isAiAssisted
                    ? theme.colorScheme.tertiary
                    : theme.colorScheme.primary,
              ),
            ),
          if (item.explanationTr != null) Text(item.explanationTr!),
        ],
      ),
    );
  }
}

class _NutritionCard extends StatelessWidget {
  const _NutritionCard({
    required this.nutrition,
    this.nutriScoreGrade,
    this.novaGroup,
  });

  final NutritionInfo nutrition;
  final String? nutriScoreGrade;
  final int? novaGroup;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);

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
                Text(
                  'Ölçü temeli: ${nutrition.basis.labelTr}',
                  style: theme.textTheme.labelLarge?.copyWith(
                    fontWeight: FontWeight.w700,
                  ),
                ),
                const Spacer(),
                if (nutriScoreGrade != null)
                  Padding(
                    padding: const EdgeInsets.only(right: 6),
                    child: Chip(
                      visualDensity: VisualDensity.compact,
                      label: Text('Nutri-Score $nutriScoreGrade'),
                    ),
                  ),
                if (novaGroup != null)
                  Chip(
                    visualDensity: VisualDensity.compact,
                    label: Text('NOVA $novaGroup'),
                  ),
              ],
            ),
            if (nutriScoreGrade != null || novaGroup != null)
              Padding(
                padding: const EdgeInsets.only(top: 4),
                child: Text(
                  'Nutri-Score ve NOVA değerleri Open Food Facts kaynaklıdır.',
                  style: theme.textTheme.bodySmall?.copyWith(
                    color: theme.colorScheme.onSurfaceVariant,
                  ),
                ),
              ),
            const Divider(height: 20),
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
