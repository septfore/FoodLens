import 'package:flutter/material.dart';
import 'package:provider/provider.dart';

import '../../config/router.dart';
import '../../core/api_exception.dart';
import '../../core/widgets/data_quality_badge.dart';
import '../../core/widgets/disclaimer_card.dart';
import '../../core/widgets/empty_view.dart';
import '../../core/widgets/error_view.dart';
import '../../core/widgets/loading_view.dart';
import '../../core/widgets/source_chip.dart';
import '../../core/widgets/status_banner.dart';
import '../../models/alternative.dart';
import '../../models/analysis_result.dart';
import '../../models/enums.dart';
import '../../repositories/product_repository.dart';
import '../product/contribute_product_screen.dart';
import '../profile/profile_view_model.dart';

/// `AlternativesScreen` açılırken hedef ürün bilgilerini taşıyan parametreler.
class AlternativesArgs {
  const AlternativesArgs({
    this.barcode,
    this.productName,
    this.categoryTag,
    this.targetNutrition,
  });

  final String? barcode;
  final String? productName;
  final String? categoryTag;
  final NutritionInfo? targetNutrition;
}

/// Aynı kategorideki ve aynı ölçü temelindeki (`100 g` / `100 ml`) kısıtlama
/// uyumlu alternatif ürünleri şeffaf besin farklarıyla karşılaştırır.
class AlternativesScreen extends StatefulWidget {
  const AlternativesScreen({
    super.key,
    required this.args,
  });

  final AlternativesArgs args;

  @override
  State<AlternativesScreen> createState() => _AlternativesScreenState();
}

class _AlternativesScreenState extends State<AlternativesScreen> {
  bool _isLoading = false;
  String? _errorMessage;
  AlternativesComparison? _comparison;
  String? _selectedCategoryTag;
  bool _openingProduct = false;

  @override
  void initState() {
    super.initState();
    _selectedCategoryTag = widget.args.categoryTag;
    if ((widget.args.barcode != null && widget.args.barcode!.isNotEmpty) ||
        (_selectedCategoryTag != null && _selectedCategoryTag!.isNotEmpty)) {
      WidgetsBinding.instance.addPostFrameCallback((_) => _loadAlternatives());
    }
  }

  Future<void> _loadAlternatives({String? overrideCategory}) async {
    final categoryToUse = overrideCategory ?? _selectedCategoryTag;
    final hasBarcode =
        widget.args.barcode != null && widget.args.barcode!.trim().isNotEmpty;
    if (!hasBarcode && (categoryToUse == null || categoryToUse.isEmpty)) {
      return;
    }

    setState(() {
      _isLoading = true;
      _errorMessage = null;
      if (overrideCategory != null) {
        _selectedCategoryTag = overrideCategory;
      }
    });

    try {
      final repo = context.read<ProductRepository>();
      final restrictions = context.read<ProfileViewModel>().restrictions;

      final AlternativesComparison result;
      if (hasBarcode) {
        result = await repo.fetchAlternativesForBarcode(
          barcode: widget.args.barcode!,
          restrictions: restrictions,
          categoryTag: overrideCategory ?? _selectedCategoryTag,
          limit: 5,
        );
      } else {
        result = await repo.fetchAlternativesByCategory(
          categoryTag: categoryToUse!,
          restrictions: restrictions,
          comparisonBasis: widget.args.targetNutrition?.basis,
          targetNutrition: widget.args.targetNutrition,
          limit: 5,
        );
      }

      if (!mounted) return;
      setState(() {
        _comparison = result;
        if (result.categoryTag != null) {
          _selectedCategoryTag = result.categoryTag;
        }
      });
    } on ApiException catch (e) {
      if (!mounted) return;
      setState(() => _errorMessage = e.message);
    } catch (_) {
      if (!mounted) return;
      setState(() {
        _errorMessage =
            'Alternatif ürünler yüklenirken beklenmeyen bir hata oluştu.';
      });
    } finally {
      if (mounted) {
        setState(() => _isLoading = false);
      }
    }
  }

  Future<void> _openAlternativeDetail(AlternativeProductItem item) async {
    if (_openingProduct) return;
    setState(() => _openingProduct = true);
    try {
      final product = await context.read<ProductRepository>().fetchByBarcode(
        item.barcode,
      );
      if (!mounted) return;
      await Navigator.of(context).pushNamed(
        AppRoutes.productDetail,
        arguments: product,
      );
    } on ApiException catch (e) {
      if (!mounted) return;
      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(content: Text(e.message)),
      );
    } finally {
      if (mounted) {
        setState(() => _openingProduct = false);
      }
    }
  }

  Future<void> _openContributeForCategory() async {
    final saved = await Navigator.of(context).pushNamed(
      AppRoutes.contributeProduct,
      arguments: ContributeProductArgs(
        categoryTag: _selectedCategoryTag,
      ),
    );
    if (saved == true && mounted) {
      await _loadAlternatives();
    }
  }

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final restrictionCount = context
        .watch<ProfileViewModel>()
        .restrictions
        .length;

    return Scaffold(
      appBar: AppBar(
        title: const Text('Alternatif Karşılaştırması'),
        actions: [
          IconButton(
            tooltip: 'Bu kategoriye ürün ekle',
            icon: const Icon(Icons.add_box_outlined),
            onPressed: _openContributeForCategory,
          ),
        ],
      ),
      body: ListView(
        padding: const EdgeInsets.fromLTRB(16, 8, 16, 28),
        children: [
          // 1. Hedef ürün ve kategori seçici kartı
          Card(
            child: Padding(
              padding: const EdgeInsets.all(14),
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Text(
                    widget.args.productName ?? 'Kategori Alternatifleri',
                    style: theme.textTheme.titleMedium?.copyWith(
                      fontWeight: FontWeight.w700,
                    ),
                  ),
                  const SizedBox(height: 4),
                  Text(
                    'Profilinizdeki $restrictionCount kısıtlama ile deterministik '
                    'kural motorundan geçirilir; çelişen veya verisi yetersiz '
                    'adaylar elenir.',
                    style: theme.textTheme.bodySmall?.copyWith(
                      color: theme.colorScheme.onSurfaceVariant,
                    ),
                  ),
                  const SizedBox(height: 12),
                  Text(
                    'Karşılaştırma Kategorisi',
                    style: theme.textTheme.labelMedium?.copyWith(
                      fontWeight: FontWeight.w700,
                    ),
                  ),
                  const SizedBox(height: 6),
                  Wrap(
                    spacing: 8,
                    runSpacing: 6,
                    children: [
                      for (final cat in ProductCategoryOption.standard)
                        ChoiceChip(
                          visualDensity: VisualDensity.compact,
                          label: Text(cat.labelTr),
                          selected: _selectedCategoryTag == cat.tag,
                          onSelected: _isLoading
                              ? null
                              : (_) =>
                                  _loadAlternatives(overrideCategory: cat.tag),
                        ),
                    ],
                  ),
                ],
              ),
            ),
          ),
          const SizedBox(height: 12),

          if (_isLoading)
            const Padding(
              padding: EdgeInsets.symmetric(vertical: 32),
              child: LoadingView(
                message: 'Aynı kategorideki adaylar kural motorundan geçiriliyor...',
              ),
            )
          else if (_errorMessage != null)
            ErrorView(
              message: _errorMessage!,
              onRetry: _loadAlternatives,
            )
          else if (_comparison == null)
            const EmptyView(
              icon: Icons.category_outlined,
              title: 'Bir kategori seçin',
              message:
                  'Karşılaştırma yapmak için yukarıdan ürünün kategorisini '
                  'seçebilirsiniz.',
            )
          else
            ..._buildComparisonBody(context, theme, _comparison!),
        ],
      ),
    );
  }

  List<Widget> _buildComparisonBody(
    BuildContext context,
    ThemeData theme,
    AlternativesComparison comp,
  ) {
    final excluded = comp.excludedCount;
    final basisLabel = comp.comparisonBasis?.labelTr ?? 'Belirtilmemiş';

    return [
      // Şeffaf filtreleme ve sıralama özeti
      Card(
        child: Padding(
          padding: const EdgeInsets.all(14),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Row(
                children: [
                  Icon(
                    Icons.compare_arrows,
                    size: 18,
                    color: theme.colorScheme.primary,
                  ),
                  const SizedBox(width: 8),
                  Expanded(
                    child: Text(
                      '${comp.categoryLabelTr ?? ProductCategoryOption.labelFor(comp.categoryTag)}'
                      ' · Ölçü temeli: $basisLabel',
                      style: theme.textTheme.labelLarge?.copyWith(
                        fontWeight: FontWeight.w700,
                      ),
                    ),
                  ),
                ],
              ),
              const SizedBox(height: 6),
              Text(
                comp.rankingCriteriaTr,
                style: theme.textTheme.bodySmall?.copyWith(
                  color: theme.colorScheme.onSurfaceVariant,
                ),
              ),
              if (excluded.total > 0) ...[
                const SizedBox(height: 8),
                Wrap(
                  spacing: 6,
                  runSpacing: 6,
                  children: [
                    if (excluded.conflict > 0)
                      _CountChip(label: '${excluded.conflict} çelişki elendi'),
                    if (excluded.traceWarning > 0)
                      _CountChip(
                        label: '${excluded.traceWarning} iz uyarısı elendi',
                      ),
                    if (excluded.uncertain > 0)
                      _CountChip(label: '${excluded.uncertain} belirsiz elendi'),
                    if (excluded.insufficientData > 0)
                      _CountChip(
                        label:
                            '${excluded.insufficientData} yetersiz veri / farklı birim',
                      ),
                  ],
                ),
              ],
            ],
          ),
        ),
      ),
      const SizedBox(height: 12),

      if (comp.alternatives.isEmpty)
        EmptyView(
          icon: Icons.search_off_outlined,
          title: 'Uygun alternatif bulunamadı',
          message: comp.messageTr,
          actionLabel: 'Bu Kategoriye Ürün Ekle',
          onAction: _openContributeForCategory,
        )
      else ...[
        for (final item in comp.alternatives) ...[
          _AlternativeCard(
            item: item,
            basisLabel: basisLabel,
            onTap: () => _openAlternativeDetail(item),
          ),
          const SizedBox(height: 10),
        ],
        const SizedBox(height: 6),
        DisclaimerCard(text: comp.messageTr),
      ],
    ];
  }
}

class _CountChip extends StatelessWidget {
  const _CountChip({required this.label});

  final String label;

  @override
  Widget build(BuildContext context) {
    return Container(
      padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 4),
      decoration: BoxDecoration(
        color: Theme.of(context).colorScheme.surfaceContainerHighest,
        borderRadius: BorderRadius.circular(8),
      ),
      child: Text(
        label,
        style: Theme.of(context).textTheme.labelSmall,
      ),
    );
  }
}

class _AlternativeCard extends StatelessWidget {
  const _AlternativeCard({
    required this.item,
    required this.basisLabel,
    required this.onTap,
  });

  final AlternativeProductItem item;
  final String basisLabel;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final diffChips = _buildDiffChips(item.nutritionDiff);

    return Card(
      clipBehavior: Clip.antiAlias,
      child: InkWell(
        onTap: onTap,
        child: Padding(
          padding: const EdgeInsets.all(14),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Row(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Expanded(
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        Text(
                          item.name,
                          style: theme.textTheme.titleSmall?.copyWith(
                            fontWeight: FontWeight.w700,
                          ),
                        ),
                        if (item.brand != null)
                          Text(
                            item.brand!,
                            style: theme.textTheme.bodySmall?.copyWith(
                              color: theme.colorScheme.onSurfaceVariant,
                            ),
                          ),
                      ],
                    ),
                  ),
                  const SizedBox(width: 8),
                  const StatusChip(status: AnalysisStatus.noConflictFound),
                ],
              ),
              const SizedBox(height: 10),
              Wrap(
                spacing: 6,
                runSpacing: 6,
                children: [
                  SourceChip(source: item.source),
                  DataQualityBadge(
                    prefix: 'Besin',
                    level: item.dataQuality.nutrition,
                  ),
                  if (item.scores?.nutriScoreGrade != null)
                    Chip(
                      visualDensity: VisualDensity.compact,
                      label: Text('Nutri-Score ${item.scores!.nutriScoreGrade}'),
                    ),
                  if (item.scores?.novaGroup != null)
                    Chip(
                      visualDensity: VisualDensity.compact,
                      label: Text('NOVA ${item.scores!.novaGroup}'),
                    ),
                ],
              ),
              if (item.nutrition != null) ...[
                const SizedBox(height: 10),
                Text(
                  'Besin değerleri ($basisLabel): ${_nutritionSummary(item.nutrition!)}',
                  style: theme.textTheme.bodySmall,
                ),
              ],
              if (diffChips.isNotEmpty) ...[
                const SizedBox(height: 8),
                Wrap(
                  spacing: 6,
                  runSpacing: 6,
                  children: diffChips,
                ),
              ],
              if (item.notesTr.isNotEmpty) ...[
                const SizedBox(height: 8),
                for (final note in item.notesTr)
                  Padding(
                    padding: const EdgeInsets.only(top: 2),
                    child: Text(
                      '• $note',
                      style: theme.textTheme.bodySmall?.copyWith(
                        color: theme.colorScheme.onSurfaceVariant,
                      ),
                    ),
                  ),
              ],
            ],
          ),
        ),
      ),
    );
  }

  String _nutritionSummary(NutritionInfo n) {
    final parts = <String>[
      if (n.energyKcal != null) '${n.energyKcal!.toStringAsFixed(0)} kcal',
      if (n.sugarsG != null) 'Şeker ${n.sugarsG} g',
      if (n.saturatedFatG != null) 'Doymuş yağ ${n.saturatedFatG} g',
      if (n.proteinG != null) 'Protein ${n.proteinG} g',
      if (n.saltG != null) 'Tuz ${n.saltG} g',
    ];
    return parts.isEmpty ? 'Özet bilgi yok' : parts.join(' · ');
  }

  List<Widget> _buildDiffChips(NutritionDiff? diff) {
    if (diff == null) return const <Widget>[];
    final items = <(String, double?, String, bool)>[
      ('Enerji', diff.energyKcal, 'kcal', true),
      ('Şeker', diff.sugarsG, 'g', true),
      ('Doymuş yağ', diff.saturatedFatG, 'g', true),
      ('Tuz', diff.saltG, 'g', true),
      ('Protein', diff.proteinG, 'g', false),
      ('Lif', diff.fiberG, 'g', false),
    ];

    final widgets = <Widget>[];
    for (final (label, val, unit, lowerIsBetter) in items) {
      if (val == null || val == 0) continue;
      final sign = val > 0 ? '+' : '';
      final formatted = val == val.roundToDouble()
          ? val.toInt().toString()
          : val.toStringAsFixed(1);
      final isFavorable = lowerIsBetter ? val < 0 : val > 0;
      widgets.add(
        Container(
          padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 4),
          decoration: BoxDecoration(
            color: isFavorable
                ? const Color(0xFFE6F4EA)
                : const Color(0xFFF3F4F6),
            borderRadius: BorderRadius.circular(8),
          ),
          child: Text(
            '$label: $sign$formatted $unit',
            style: TextStyle(
              fontSize: 12,
              fontWeight: FontWeight.w600,
              color: isFavorable
                  ? const Color(0xFF137333)
                  : const Color(0xFF374151),
            ),
          ),
        ),
      );
    }
    return widgets;
  }
}
