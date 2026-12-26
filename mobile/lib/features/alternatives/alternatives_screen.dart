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
import '../../models/compare_result.dart';
import '../../models/enums.dart';
import '../../repositories/product_repository.dart';
import '../compare/compare_products_screen.dart';
import '../product/contribute_product_screen.dart';
import '../profile/profile_view_model.dart';

/// `AlternativesScreen` açılırken hedef ürün bilgilerini taşıyan parametreler.
class AlternativesArgs {
  const AlternativesArgs({
    this.barcode,
    this.productName,
    this.categoryTag,
    this.productGroupKey,
    this.targetNutrition,
    this.targetIngredientsText,
  });

  final String? barcode;
  final String? productName;
  final String? categoryTag;
  final String? productGroupKey;
  final NutritionInfo? targetNutrition;
  final String? targetIngredientsText;
}

/// Marka bazlı aynı ürün (`brand_group`) ve genel kategori (`category`)
/// karşılaştırma ekranı.
///
/// Özellikler:
/// - 2 kademeli mod seçici: Marka Grubu (Aynı Ürün) ↔ Genel Kategori
/// - Kullanıcı önceliğine göre şeffaf sıralama (yağ, şeker, protein, tuz, katkı, Nutri-Score)
/// - `100 ml / 100 g` ↔ `1 Paket (ör. 200 ml)` görünüm geçişi
/// - Deterministik içerik / katkı (E-kod) fark rozetleri
/// - 2 markayı yan yana tablo halinde kıyaslayan alt pencere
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

  AlternativeSortBy _sortBy = AlternativeSortBy.nutriscore;
  bool _showPerPack = false;
  bool _openingProduct = false;

  @override
  void initState() {
    super.initState();
    WidgetsBinding.instance.addPostFrameCallback((_) => _loadAlternatives());
  }

  Future<void> _loadAlternatives({
    AlternativeSortBy? overrideSortBy,
  }) async {
    final nextSort = overrideSortBy ?? _sortBy;
    final hasBarcode =
        widget.args.barcode != null && widget.args.barcode!.trim().isNotEmpty;
    final hasAutoInput =
        (widget.args.productGroupKey != null &&
            widget.args.productGroupKey!.trim().isNotEmpty) ||
        (widget.args.categoryTag != null &&
            widget.args.categoryTag!.trim().isNotEmpty) ||
        (widget.args.productName != null &&
            widget.args.productName!.trim().isNotEmpty) ||
        (widget.args.targetIngredientsText != null &&
            widget.args.targetIngredientsText!.trim().isNotEmpty);

    if (!hasBarcode && !hasAutoInput) {
      setState(() {
        _sortBy = nextSort;
        _comparison = null;
        _errorMessage = null;
      });
      return;
    }

    setState(() {
      _isLoading = true;
      _errorMessage = null;
      _sortBy = nextSort;
    });

    try {
      final repo = context.read<ProductRepository>();
      final restrictions = context.read<ProfileViewModel>().restrictions;

      final AlternativesComparison result;
      if (hasBarcode) {
        // Backend otomatik olarak ürünün kendi marka grubunu veya OFF dar→geniş
        // kategorisini tespit edip benzer ürünleri getirir.
        result = await repo.fetchAlternativesForBarcode(
          barcode: widget.args.barcode!,
          restrictions: restrictions,
          productGroupKey: widget.args.productGroupKey,
          sortBy: nextSort,
          limit: 8,
        );
      } else {
        result = await repo.fetchAlternativesByCategory(
          productGroupKey: widget.args.productGroupKey,
          categoryTag: widget.args.categoryTag,
          targetName: widget.args.productName,
          restrictions: restrictions,
          comparisonBasis: widget.args.targetNutrition?.basis,
          targetNutrition: widget.args.targetNutrition,
          targetIngredientsText: widget.args.targetIngredientsText,
          sortBy: nextSort,
          limit: 8,
        );
      }

      if (!mounted) return;
      setState(() {
        _comparison = result;
        if (!result.hasPackNutrition) {
          _showPerPack = false;
        }
      });
    } on ApiException catch (e) {
      if (!mounted) return;
      setState(() => _errorMessage = e.message);
    } catch (_) {
      if (!mounted) return;
      setState(() {
        _errorMessage =
            'Benzer ürünler yüklenirken beklenmeyen bir hata oluştu.';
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

  Future<void> _openContributeForSelection() async {
    final activeGroupKey =
        _comparison?.productGroup?.key ?? widget.args.productGroupKey;
    final activeGroup = ProductGroupOption.findByKey(activeGroupKey);
    final saved = await Navigator.of(context).pushNamed(
      AppRoutes.contributeProduct,
      arguments: ContributeProductArgs(
        categoryTag:
            _comparison?.categoryTag ??
            widget.args.categoryTag ??
            activeGroup?.parentCategoryTag,
        productGroupKey: activeGroupKey,
        quantityUnit: activeGroup?.expectedUnit,
        quantityValue: activeGroup?.targetPackValue,
      ),
    );
    if (saved == true && mounted) {
      await _loadAlternatives();
    }
  }

  void _openDirectCompare() {
    final hasSource =
        (widget.args.barcode != null && widget.args.barcode!.trim().isNotEmpty) ||
        (widget.args.targetIngredientsText != null &&
            widget.args.targetIngredientsText!.trim().isNotEmpty);
    Navigator.of(context).pushNamed(
      AppRoutes.compare,
      arguments: CompareProductsArgs(
        initialProductA: hasSource
            ? CompareItemInput(
                barcode: widget.args.barcode,
                name: widget.args.productName,
                ingredientsText: widget.args.targetIngredientsText,
                nutrition: widget.args.targetNutrition,
              )
            : null,
      ),
    );
  }

  void _openSideBySideSheet(
    AlternativesComparison comp,
    AlternativeProductItem candidate,
  ) {
    showModalBottomSheet<void>(
      context: context,
      isScrollControlled: true,
      showDragHandle: true,
      builder: (sheetContext) => _SideBySideComparisonSheet(
        comparison: comp,
        candidate: candidate,
        initialPerPack: _showPerPack && candidate.packNutrition != null,
        onOpenDetail: () {
          Navigator.of(sheetContext).pop();
          _openAlternativeDetail(candidate);
        },
      ),
    );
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
        title: const Text('Marka & Alternatif Karşılaştır'),
        actions: [
          IconButton(
            tooltip: 'Bu gruba / kategoriye ürün ekle',
            icon: const Icon(Icons.add_box_outlined),
            onPressed: _openContributeForSelection,
          ),
        ],
      ),
      body: ListView(
        padding: const EdgeInsets.fromLTRB(16, 8, 16, 28),
        children: [
          // 1. Taranan ürün, otomatik tespit edilen tür ve sıralama önceliği
          Card(
            child: Padding(
              padding: const EdgeInsets.all(14),
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Text(
                    widget.args.productName ?? 'Benzer Ürün Karşılaştırması',
                    style: theme.textTheme.titleMedium?.copyWith(
                      fontWeight: FontWeight.w700,
                    ),
                  ),
                  const SizedBox(height: 4),
                  Text(
                    'Taranan ürünün türü otomatik tespit edilir; profilinizdeki '
                    '$restrictionCount kısıtlamayla çelişen veya farklı ölçü '
                    'birimindeki ürünler elenir.',
                    style: theme.textTheme.bodySmall?.copyWith(
                      color: theme.colorScheme.onSurfaceVariant,
                    ),
                  ),
                  if (_comparison != null) ...[
                    const SizedBox(height: 10),
                    Wrap(
                      spacing: 8,
                      runSpacing: 6,
                      children: [
                        Chip(
                          visualDensity: VisualDensity.compact,
                          avatar: Icon(
                            _comparison!.isBrandGroupMode
                                ? Icons.storefront_outlined
                                : Icons.auto_awesome_outlined,
                            size: 16,
                          ),
                          label: Text(
                            _comparison!.isBrandGroupMode &&
                                    _comparison!.productGroup != null
                                ? 'Aynı ürün grubu: ${_comparison!.productGroup!.nameTr}'
                                : 'Tespit edilen tür: ${_comparison!.categoryLabelTr ?? ProductCategoryOption.labelFor(_comparison!.categoryTag)}',
                          ),
                        ),
                      ],
                    ),
                  ],

                  const SizedBox(height: 12),
                  Text(
                    'Sıralama Önceliği',
                    style: theme.textTheme.labelMedium?.copyWith(
                      fontWeight: FontWeight.w700,
                    ),
                  ),
                  const SizedBox(height: 6),
                  SingleChildScrollView(
                    scrollDirection: Axis.horizontal,
                    child: Row(
                      children: [
                        for (final opt in AlternativeSortBy.values)
                          Padding(
                            padding: const EdgeInsets.only(right: 6),
                            child: ChoiceChip(
                              visualDensity: VisualDensity.compact,
                              label: Text(opt.labelTr),
                              selected: _sortBy == opt,
                              onSelected: _isLoading
                                  ? null
                                  : (_) => _loadAlternatives(
                                      overrideSortBy: opt,
                                    ),
                            ),
                          ),
                      ],
                    ),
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
                message: 'Bu ürüne benzer markalar kural motoru ve besin farklarıyla aranıyor...',
              ),
            )
          else if (_errorMessage != null)
            ErrorView(
              message: _errorMessage!,
              onRetry: _loadAlternatives,
            )
          else if (_comparison == null)
            EmptyView(
              icon: Icons.compare_arrows,
              title: 'Benzer ürün aramak için ürün gerekli',
              message:
                  'Önce bir ürün barkodu tarayın ya da iki ürünü doğrudan yan '
                  'yana kıyaslayın.',
              actionLabel: '2 Ürünü Yan Yana Kıyasla',
              onAction: _openDirectCompare,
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
    final titleHeader = comp.isBrandGroupMode && comp.productGroup != null
        ? 'Marka Grubu: ${comp.productGroup!.nameTr}'
        : (comp.categoryLabelTr ?? ProductCategoryOption.labelFor(comp.categoryTag));
    final packToggleLabel = comp.targetPackLabelTr ?? '1 Paket';

    return [
      // Şeffaf filtreleme, sıralama ve 100 ml/g ↔ 1 Paket geçiş kartı
      Card(
        child: Padding(
          padding: const EdgeInsets.all(14),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Row(
                children: [
                  Icon(
                    comp.isBrandGroupMode
                        ? Icons.storefront_outlined
                        : Icons.compare_arrows,
                    size: 18,
                    color: theme.colorScheme.primary,
                  ),
                  const SizedBox(width: 8),
                  Expanded(
                    child: Text(
                      '$titleHeader · Ölçü: $basisLabel',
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
              if (comp.hasPackNutrition) ...[
                const SizedBox(height: 10),
                Row(
                  children: [
                    Text(
                      'Gösterim:',
                      style: theme.textTheme.labelMedium?.copyWith(
                        fontWeight: FontWeight.w700,
                      ),
                    ),
                    const SizedBox(width: 8),
                    Expanded(
                      child: SegmentedButton<bool>(
                        style: const ButtonStyle(
                          visualDensity: VisualDensity.compact,
                        ),
                        segments: [
                          ButtonSegment(value: false, label: Text(basisLabel)),
                          ButtonSegment(
                            value: true,
                            label: Text(packToggleLabel),
                          ),
                        ],
                        selected: {_showPerPack},
                        onSelectionChanged: (next) =>
                            setState(() => _showPerPack = next.first),
                      ),
                    ),
                  ],
                ),
              ],
              if (excluded.total > 0) ...[
                const SizedBox(height: 10),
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
                            '${excluded.insufficientData} yetersiz veri / farklı boyut',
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
          title: 'Bu ürün türünde benzer ürün bulunamadı',
          message:
              '${comp.messageTr} İstersen elindeki başka bir ürünü doğrudan yan '
              'yana kıyaslayabilirsin.',
          actionLabel: 'Başka Ürünle Yan Yana Kıyasla',
          onAction: _openDirectCompare,
        )
      else ...[
        for (final item in comp.alternatives) ...[
          _AlternativeCard(
            item: item,
            basisLabel: basisLabel,
            showPerPack: _showPerPack,
            canCompareSideBySide:
                comp.targetNutrition != null || item.ingredientDiff != null,
            onTap: () => _openAlternativeDetail(item),
            onSideBySide: () => _openSideBySideSheet(comp, item),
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
    required this.showPerPack,
    required this.canCompareSideBySide,
    required this.onTap,
    required this.onSideBySide,
  });

  final AlternativeProductItem item;
  final String basisLabel;
  final bool showPerPack;
  final bool canCompareSideBySide;
  final VoidCallback onTap;
  final VoidCallback onSideBySide;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final usePack = showPerPack && item.packNutrition != null;
    final activeNutrition = usePack ? item.packNutrition : item.nutrition;
    final activeBasisLabel = usePack
        ? (item.packLabelTr ?? '1 paket')
        : basisLabel;
    final activeDiff = usePack
        ? (item.packNutritionDiff ?? item.nutritionDiff)
        : item.nutritionDiff;
    final diffNoteForPack =
        usePack && item.packNutritionDiff == null && item.nutritionDiff != null;

    final diffChips = _buildDiffChips(activeDiff);
    final absentTags = item.ingredientDiff?.absentInCandidateTr ?? const [];
    final extraTags = item.ingredientDiff?.extraInCandidateTr ?? const [];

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
                        if (item.brand != null && item.brand!.isNotEmpty)
                          Text(
                            item.brand!,
                            style: theme.textTheme.labelMedium?.copyWith(
                              color: theme.colorScheme.primary,
                              fontWeight: FontWeight.w700,
                            ),
                          ),
                        Text(
                          item.name,
                          style: theme.textTheme.titleSmall?.copyWith(
                            fontWeight: FontWeight.w700,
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
                  Chip(
                    visualDensity: VisualDensity.compact,
                    label: Text(
                      item.additiveCount == 0
                          ? '0 katkı (E-kod)'
                          : '${item.additiveCount} katkı (E-kod)',
                    ),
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

              // Deterministik "Bu markada yok" içerik/katkı farkı rozetleri
              if (absentTags.isNotEmpty) ...[
                const SizedBox(height: 10),
                Wrap(
                  spacing: 6,
                  runSpacing: 6,
                  children: [
                    for (final label in absentTags.take(5))
                      Container(
                        padding: const EdgeInsets.symmetric(
                          horizontal: 8,
                          vertical: 4,
                        ),
                        decoration: BoxDecoration(
                          color: const Color(0xFFE6F4EA),
                          borderRadius: BorderRadius.circular(8),
                        ),
                        child: Row(
                          mainAxisSize: MainAxisSize.min,
                          children: [
                            const Icon(
                              Icons.check_circle_outline,
                              size: 14,
                              color: Color(0xFF137333),
                            ),
                            const SizedBox(width: 4),
                            Text(
                              label,
                              style: const TextStyle(
                                fontSize: 12,
                                fontWeight: FontWeight.w600,
                                color: Color(0xFF137333),
                              ),
                            ),
                          ],
                        ),
                      ),
                  ],
                ),
              ],

              if (activeNutrition != null) ...[
                const SizedBox(height: 10),
                Text(
                  'Besin ($activeBasisLabel): ${_nutritionSummary(activeNutrition)}',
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
                if (diffNoteForPack)
                  Padding(
                    padding: const EdgeInsets.only(top: 4),
                    child: Text(
                      'Fark rozetleri ambalaj ağırlıkları farklı olduğu için $basisLabel üzerinden gösterilir.',
                      style: theme.textTheme.labelSmall?.copyWith(
                        color: theme.colorScheme.onSurfaceVariant,
                      ),
                    ),
                  ),
              ],

              if (extraTags.isNotEmpty) ...[
                const SizedBox(height: 8),
                Text(
                  'Bu markada ek bileşenler: ${extraTags.join(', ')}',
                  style: theme.textTheme.bodySmall?.copyWith(
                    color: theme.colorScheme.onSurfaceVariant,
                  ),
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

              const SizedBox(height: 10),
              Row(
                mainAxisAlignment: MainAxisAlignment.end,
                children: [
                  if (canCompareSideBySide)
                    TextButton.icon(
                      onPressed: onSideBySide,
                      icon: const Icon(Icons.view_column_outlined, size: 18),
                      label: const Text('Yan Yana Karşılaştır'),
                    ),
                  const SizedBox(width: 4),
                  OutlinedButton(
                    onPressed: onTap,
                    child: const Text('Ürün Detayı'),
                  ),
                ],
              ),
            ],
          ),
        ),
      ),
    );
  }

  String _nutritionSummary(NutritionInfo n) {
    final parts = <String>[
      if (n.energyKcal != null) '${n.energyKcal!.toStringAsFixed(0)} kcal',
      if (n.fatG != null) 'Yağ ${_fmtVal(n.fatG!)} g',
      if (n.sugarsG != null) 'Şeker ${_fmtVal(n.sugarsG!)} g',
      if (n.proteinG != null) 'Protein ${_fmtVal(n.proteinG!)} g',
      if (n.saltG != null) 'Tuz ${_fmtVal(n.saltG!)} g',
    ];
    return parts.isEmpty ? 'Özet bilgi yok' : parts.join(' · ');
  }

  List<Widget> _buildDiffChips(NutritionDiff? diff) {
    if (diff == null) return const <Widget>[];
    final items = <(String, double?, String, bool)>[
      ('Yağ', diff.fatG, 'g', true),
      ('Doymuş yağ', diff.saturatedFatG, 'g', true),
      ('Şeker', diff.sugarsG, 'g', true),
      ('Enerji', diff.energyKcal, 'kcal', true),
      ('Tuz', diff.saltG, 'g', true),
      ('Protein', diff.proteinG, 'g', false),
      ('Lif', diff.fiberG, 'g', false),
    ];

    final widgets = <Widget>[];
    for (final (label, val, unit, lowerIsBetter) in items) {
      if (val == null || val == 0) continue;
      final sign = val > 0 ? '+' : '';
      final formatted = _fmtVal(val);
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

/// 2 markayı sayısal besin tablosu ve içerik farklarıyla yan yana kıyaslar.
class _SideBySideComparisonSheet extends StatefulWidget {
  const _SideBySideComparisonSheet({
    required this.comparison,
    required this.candidate,
    required this.initialPerPack,
    required this.onOpenDetail,
  });

  final AlternativesComparison comparison;
  final AlternativeProductItem candidate;
  final bool initialPerPack;
  final VoidCallback onOpenDetail;

  @override
  State<_SideBySideComparisonSheet> createState() =>
      _SideBySideComparisonSheetState();
}

class _SideBySideComparisonSheetState
    extends State<_SideBySideComparisonSheet> {
  late bool _perPack;

  @override
  void initState() {
    super.initState();
    _perPack = widget.initialPerPack;
  }

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final comp = widget.comparison;
    final cand = widget.candidate;
    final canTogglePack =
        comp.targetPackNutrition != null && cand.packNutrition != null;
    final usePack = _perPack && canTogglePack;

    final targetNut = usePack ? comp.targetPackNutrition : comp.targetNutrition;
    final candNut = usePack ? cand.packNutrition : cand.nutrition;
    final diff = usePack ? cand.packNutritionDiff : cand.nutritionDiff;
    final basisText = usePack
        ? (cand.packLabelTr ?? comp.targetPackLabelTr ?? '1 Paket')
        : (comp.comparisonBasis?.labelTr ?? '100 g / 100 ml');

    final targetHeader = comp.targetBrand?.isNotEmpty == true
        ? comp.targetBrand!
        : (comp.targetName ?? 'Taranan Ürün');
    final candHeader = cand.brand?.isNotEmpty == true ? cand.brand! : cand.name;

    final rows = <(String, double?, double?, double?, String, bool)>[
      (
        'Enerji',
        targetNut?.energyKcal,
        candNut?.energyKcal,
        diff?.energyKcal,
        'kcal',
        true,
      ),
      ('Yağ', targetNut?.fatG, candNut?.fatG, diff?.fatG, 'g', true),
      (
        'Doymuş yağ',
        targetNut?.saturatedFatG,
        candNut?.saturatedFatG,
        diff?.saturatedFatG,
        'g',
        true,
      ),
      (
        'Karbonhidrat',
        targetNut?.carbohydratesG,
        candNut?.carbohydratesG,
        diff?.carbohydratesG,
        'g',
        true,
      ),
      (
        'Şeker',
        targetNut?.sugarsG,
        candNut?.sugarsG,
        diff?.sugarsG,
        'g',
        true,
      ),
      ('Lif', targetNut?.fiberG, candNut?.fiberG, diff?.fiberG, 'g', false),
      (
        'Protein',
        targetNut?.proteinG,
        candNut?.proteinG,
        diff?.proteinG,
        'g',
        false,
      ),
      ('Tuz', targetNut?.saltG, candNut?.saltG, diff?.saltG, 'g', true),
    ];

    final ingDiff = cand.ingredientDiff;

    return DraggableScrollableSheet(
      expand: false,
      initialChildSize: 0.78,
      minChildSize: 0.5,
      maxChildSize: 0.94,
      builder: (_, scrollController) => ListView(
        controller: scrollController,
        padding: const EdgeInsets.fromLTRB(16, 0, 16, 28),
        children: [
          Text(
            'Yan Yana Marka Karşılaştırması',
            style: theme.textTheme.titleLarge?.copyWith(
              fontWeight: FontWeight.w700,
            ),
          ),
          const SizedBox(height: 4),
          Text(
            'Ölçü temeli: $basisText',
            style: theme.textTheme.bodySmall?.copyWith(
              color: theme.colorScheme.onSurfaceVariant,
            ),
          ),
          if (canTogglePack) ...[
            const SizedBox(height: 10),
            SegmentedButton<bool>(
              style: const ButtonStyle(visualDensity: VisualDensity.compact),
              segments: [
                ButtonSegment(
                  value: false,
                  label: Text(comp.comparisonBasis?.labelTr ?? '100 g/ml'),
                ),
                ButtonSegment(
                  value: true,
                  label: Text(cand.packLabelTr ?? '1 Paket'),
                ),
              ],
              selected: {_perPack},
              onSelectionChanged: (s) => setState(() => _perPack = s.first),
            ),
          ],
          const SizedBox(height: 14),

          // Sütun başlıkları
          Container(
            padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 8),
            decoration: BoxDecoration(
              color: theme.colorScheme.surfaceContainerHighest,
              borderRadius: BorderRadius.circular(10),
            ),
            child: Row(
              children: [
                const Expanded(
                  flex: 3,
                  child: Text(
                    'Besin Öğesi',
                    style: TextStyle(fontWeight: FontWeight.w700, fontSize: 12),
                  ),
                ),
                Expanded(
                  flex: 2,
                  child: Text(
                    targetHeader,
                    textAlign: TextAlign.right,
                    maxLines: 2,
                    overflow: TextOverflow.ellipsis,
                    style: const TextStyle(
                      fontWeight: FontWeight.w700,
                      fontSize: 12,
                    ),
                  ),
                ),
                Expanded(
                  flex: 2,
                  child: Text(
                    candHeader,
                    textAlign: TextAlign.right,
                    maxLines: 2,
                    overflow: TextOverflow.ellipsis,
                    style: TextStyle(
                      fontWeight: FontWeight.w700,
                      fontSize: 12,
                      color: theme.colorScheme.primary,
                    ),
                  ),
                ),
                const Expanded(
                  flex: 2,
                  child: Text(
                    'Fark',
                    textAlign: TextAlign.right,
                    style: TextStyle(fontWeight: FontWeight.w700, fontSize: 12),
                  ),
                ),
              ],
            ),
          ),
          const SizedBox(height: 4),

          for (final (label, tVal, cVal, dVal, unit, lowerIsBetter) in rows)
            if (tVal != null || cVal != null)
              Container(
                padding: const EdgeInsets.symmetric(
                  horizontal: 10,
                  vertical: 8,
                ),
                decoration: BoxDecoration(
                  border: Border(
                    bottom: BorderSide(
                      color: theme.colorScheme.outlineVariant.withValues(
                        alpha: 0.4,
                      ),
                    ),
                  ),
                ),
                child: Row(
                  children: [
                    Expanded(
                      flex: 3,
                      child: Text(label, style: theme.textTheme.bodySmall),
                    ),
                    Expanded(
                      flex: 2,
                      child: Text(
                        tVal != null ? '${_fmtVal(tVal)} $unit' : '—',
                        textAlign: TextAlign.right,
                        style: theme.textTheme.bodySmall,
                      ),
                    ),
                    Expanded(
                      flex: 2,
                      child: Text(
                        cVal != null ? '${_fmtVal(cVal)} $unit' : '—',
                        textAlign: TextAlign.right,
                        style: theme.textTheme.bodySmall?.copyWith(
                          fontWeight: FontWeight.w700,
                        ),
                      ),
                    ),
                    Expanded(
                      flex: 2,
                      child: Text(
                        _formatSignedDiff(dVal, unit),
                        textAlign: TextAlign.right,
                        style: theme.textTheme.bodySmall?.copyWith(
                          fontWeight: FontWeight.w700,
                          color: _diffColor(dVal, lowerIsBetter, theme),
                        ),
                      ),
                    ),
                  ],
                ),
              ),

          // Katkı (E-kod) satırı
          if (comp.targetAdditiveCount != null || ingDiff != null)
            Container(
              padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 8),
              child: Row(
                children: [
                  Expanded(
                    flex: 3,
                    child: Text(
                      'Katkı (E-kod)',
                      style: theme.textTheme.bodySmall?.copyWith(
                        fontWeight: FontWeight.w600,
                      ),
                    ),
                  ),
                  Expanded(
                    flex: 2,
                    child: Text(
                      '${comp.targetAdditiveCount ?? ingDiff?.additiveCountTarget ?? 0}',
                      textAlign: TextAlign.right,
                      style: theme.textTheme.bodySmall,
                    ),
                  ),
                  Expanded(
                    flex: 2,
                    child: Text(
                      '${cand.additiveCount}',
                      textAlign: TextAlign.right,
                      style: theme.textTheme.bodySmall?.copyWith(
                        fontWeight: FontWeight.w700,
                      ),
                    ),
                  ),
                  Expanded(
                    flex: 2,
                    child: Text(
                      _formatSignedDiff(
                        (cand.additiveCount -
                                (comp.targetAdditiveCount ??
                                    ingDiff?.additiveCountTarget ??
                                    0))
                            .toDouble(),
                        '',
                      ),
                      textAlign: TextAlign.right,
                      style: theme.textTheme.bodySmall?.copyWith(
                        fontWeight: FontWeight.w700,
                        color: _diffColor(
                          (cand.additiveCount -
                                  (comp.targetAdditiveCount ??
                                      ingDiff?.additiveCountTarget ??
                                      0))
                              .toDouble(),
                          true,
                          theme,
                        ),
                      ),
                    ),
                  ),
                ],
              ),
            ),

          if (ingDiff != null && ingDiff.absentInCandidateTr.isNotEmpty) ...[
            const SizedBox(height: 14),
            Text(
              '$candHeader ürününde olmayanlar',
              style: theme.textTheme.titleSmall?.copyWith(
                fontWeight: FontWeight.w700,
              ),
            ),
            const SizedBox(height: 6),
            Wrap(
              spacing: 6,
              runSpacing: 6,
              children: [
                for (final label in ingDiff.absentInCandidateTr)
                  Chip(
                    visualDensity: VisualDensity.compact,
                    avatar: const Icon(
                      Icons.check_circle_outline,
                      size: 16,
                      color: Color(0xFF137333),
                    ),
                    label: Text(label),
                  ),
              ],
            ),
          ],

          if (ingDiff != null && ingDiff.extraInCandidateTr.isNotEmpty) ...[
            const SizedBox(height: 12),
            Text(
              '$candHeader ürününde fazladan bulunanlar',
              style: theme.textTheme.titleSmall?.copyWith(
                fontWeight: FontWeight.w700,
              ),
            ),
            const SizedBox(height: 6),
            Wrap(
              spacing: 6,
              runSpacing: 6,
              children: [
                for (final label in ingDiff.extraInCandidateTr)
                  Chip(
                    visualDensity: VisualDensity.compact,
                    label: Text(label),
                  ),
              ],
            ),
          ],

          const SizedBox(height: 16),
          const DisclaimerCard(
            text:
                'Bu tablo yalnızca sayısal besin ve sözlük içerik farklarını '
                'gösterir; güvenlik garantisi veya tıbbi tavsiye değildir.',
          ),
          const SizedBox(height: 12),
          FilledButton.icon(
            onPressed: widget.onOpenDetail,
            icon: const Icon(Icons.open_in_new, size: 18),
            label: const Text('Seçilen Ürünün Detayına Git'),
          ),
        ],
      ),
    );
  }

  String _formatSignedDiff(double? val, String unit) {
    if (val == null) return '—';
    if (val == 0) return '0';
    final sign = val > 0 ? '+' : '';
    final suffix = unit.isEmpty ? '' : ' $unit';
    return '$sign${_fmtVal(val)}$suffix';
  }

  Color _diffColor(double? val, bool lowerIsBetter, ThemeData theme) {
    if (val == null || val == 0) return theme.colorScheme.onSurfaceVariant;
    final favorable = lowerIsBetter ? val < 0 : val > 0;
    return favorable
        ? const Color(0xFF137333)
        : theme.colorScheme.onSurfaceVariant;
  }
}

String _fmtVal(double v) =>
    v == v.roundToDouble() ? v.toInt().toString() : v.toStringAsFixed(1);
