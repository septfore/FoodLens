import 'dart:async';

import 'package:flutter/material.dart';
import 'package:provider/provider.dart';

import '../../config/theme.dart';
import '../../core/api_exception.dart';
import '../../core/widgets/data_quality_badge.dart';
import '../../core/widgets/disclaimer_card.dart';
import '../../core/widgets/error_view.dart';
import '../../core/widgets/loading_view.dart';
import '../../core/widgets/source_chip.dart';
import '../../core/widgets/status_banner.dart';
import '../../models/analysis_result.dart';
import '../../models/compare_result.dart';
import '../../models/enums.dart';
import '../../repositories/ocr_repository.dart';
import '../../repositories/product_repository.dart';
import '../../services/ocr_service.dart';
import '../history/history_view_model.dart';
import '../profile/profile_view_model.dart';
import '../scan/barcode_camera_view.dart';
import '../subscription/entitlement_view_model.dart';
import '../subscription/paywall_screen.dart';

/// `CompareProductsScreen` açılırken ön-doldurulacak Ürün A / Ürün B bilgisi.
class CompareProductsArgs {
  const CompareProductsArgs({
    this.initialProductA,
    this.initialProductB,
  });

  final CompareItemInput? initialProductA;
  final CompareItemInput? initialProductB;
}

/// Sabit havuza bağlı kalmadan herhangi iki ürünü (barkod + barkod, barkod +
/// geçmiş ya da 2 OCR etiketi) kısıtlama, besin ve içerik/katkı farklarıyla
/// yan yana karşılaştıran ekran.
class CompareProductsScreen extends StatefulWidget {
  const CompareProductsScreen({
    super.key,
    this.args,
  });

  final CompareProductsArgs? args;

  @override
  State<CompareProductsScreen> createState() => _CompareProductsScreenState();
}

class _CompareProductsScreenState extends State<CompareProductsScreen> {
  CompareItemInput? _productA;
  CompareItemInput? _productB;
  final _barcodeControllerA = TextEditingController();
  final _barcodeControllerB = TextEditingController();

  bool _isComparing = false;
  bool _isExtractingPhoto = false;
  bool _showPerPack = false;
  String? _errorMessage;
  DirectComparisonResult? _result;

  @override
  void initState() {
    super.initState();
    _productA = widget.args?.initialProductA;
    _productB = widget.args?.initialProductB;
    if (_productA?.barcode != null) {
      _barcodeControllerA.text = _productA!.barcode!;
    }
    if (_productB?.barcode != null) {
      _barcodeControllerB.text = _productB!.barcode!;
    }
    if (_productA != null && _productB != null) {
      WidgetsBinding.instance.addPostFrameCallback((_) => _runCompare());
    }
  }

  @override
  void dispose() {
    _barcodeControllerA.dispose();
    _barcodeControllerB.dispose();
    super.dispose();
  }

  CompareItemInput? _effectiveItem(
    CompareItemInput? selected,
    TextEditingController controller,
  ) {
    if (selected != null) return selected;
    final raw = controller.text.replaceAll(RegExp(r'[\s\-]'), '');
    if (raw.length >= 8) {
      return CompareItemInput.fromBarcode(raw);
    }
    return null;
  }

  void _swapSlots() {
    setState(() {
      final tmpItem = _productA;
      _productA = _productB;
      _productB = tmpItem;

      final tmpText = _barcodeControllerA.text;
      _barcodeControllerA.text = _barcodeControllerB.text;
      _barcodeControllerB.text = tmpText;
      _result = null;
      _errorMessage = null;
    });
  }

  Future<void> _scanBarcodeForSlot({required bool isSlotA}) async {
    final detected = await showModalBottomSheet<String>(
      context: context,
      isScrollControlled: true,
      showDragHandle: true,
      builder: (sheetCtx) => Padding(
        padding: const EdgeInsets.fromLTRB(16, 0, 16, 24),
        child: BarcodeCameraView(
          onBarcodeDetected: (code) => Navigator.of(sheetCtx).pop(code),
          onClose: () => Navigator.of(sheetCtx).pop(),
        ),
      ),
    );
    if (!mounted || detected == null || detected.isEmpty) return;

    final item = CompareItemInput.fromBarcode(detected);
    setState(() {
      if (isSlotA) {
        _productA = item;
        _barcodeControllerA.text = detected;
      } else {
        _productB = item;
        _barcodeControllerB.text = detected;
      }
      _errorMessage = null;
    });

    if (_effectiveItem(_productA, _barcodeControllerA) != null &&
        _effectiveItem(_productB, _barcodeControllerB) != null) {
      await _runCompare();
    }
  }

  Future<void> _captureLabelPhotoForSlot({required bool isSlotA}) async {
    if (_isComparing || _isExtractingPhoto) return;

    final source = await showModalBottomSheet<OcrSource>(
      context: context,
      showDragHandle: true,
      builder: (sheetCtx) => SafeArea(
        child: Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            ListTile(
              leading: const Icon(Icons.photo_camera_outlined),
              title: Text(
                'Fotoğraf Çek (${isSlotA ? 'Ürün A' : 'Ürün B'})',
              ),
              subtitle: const Text(
                'İçindekiler ve besin tablosu otomatik okunur',
              ),
              onTap: () => Navigator.of(sheetCtx).pop(OcrSource.camera),
            ),
            ListTile(
              leading: const Icon(Icons.photo_library_outlined),
              title: const Text('Galeriden Seç'),
              onTap: () => Navigator.of(sheetCtx).pop(OcrSource.gallery),
            ),
          ],
        ),
      ),
    );
    if (!mounted || source == null) return;

    setState(() {
      _isExtractingPhoto = true;
      _errorMessage = null;
    });

    try {
      final ocrService = context.read<OcrService>();
      final ocrRepo = context.read<OcrRepository>();
      final picked = await ocrService.pickPhoto(source);
      if (!mounted || picked == null) return;

      CompareItemInput? extractedItem;
      try {
        final vision = await ocrRepo.extractLabel(
          imageBytes: picked.bytes,
          mimeType: picked.mimeType,
          mode: 'full_label',
        );
        if (mounted) {
          unawaited(context.read<EntitlementViewModel>().refresh(silent: true));
        }
        if (vision.hasIngredients) {
          extractedItem = vision.toCompareItemInput(
            fallbackName: isSlotA ? 'Ürün A (Fotoğraf)' : 'Ürün B (Fotoğraf)',
          );
        }
      } on ApiException catch (e) {
        if (e.isQuotaExceeded && mounted) {
          unawaited(context.read<EntitlementViewModel>().refresh(silent: true));
          await showPaywallScreen(context, triggerReason: e.message);
          if (!mounted) return;
        }
        if (ocrService.isSupported) {
          final fallback = await ocrService.recognizeBytes(
            picked.bytes,
            source: source,
          );
          if (fallback.hasReadableText) {
            extractedItem = CompareItemInput(
              name:
                  fallback.cleaned.suggestedProductName ??
                  (isSlotA ? 'Ürün A (Fotoğraf)' : 'Ürün B (Fotoğraf)'),
              ingredientsText: fallback.cleaned.suggestedText,
              sourceLabelTr: 'Etiket Fotoğrafı',
            );
          }
        }
      }

      if (!mounted) return;
      if (extractedItem == null) {
        ScaffoldMessenger.of(context).showSnackBar(
          const SnackBar(
            content: Text(
              'Fotoğraftan okunabilir içerik metni çıkarılamadı. '
              'Lütfen etiketi daha yakın ve net çekip tekrar deneyin.',
            ),
          ),
        );
        return;
      }

      setState(() {
        if (isSlotA) {
          _productA = extractedItem;
          _barcodeControllerA.clear();
        } else {
          _productB = extractedItem;
          _barcodeControllerB.clear();
        }
      });

      if (_effectiveItem(_productA, _barcodeControllerA) != null &&
          _effectiveItem(_productB, _barcodeControllerB) != null) {
        await _runCompare();
      }
    } on OcrException catch (e) {
      if (!mounted) return;
      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(content: Text(e.message)),
      );
    } catch (_) {
      if (!mounted) return;
      ScaffoldMessenger.of(context).showSnackBar(
        const SnackBar(
          content: Text('Etiket fotoğrafı okunurken beklenmeyen bir hata oluştu.'),
        ),
      );
    } finally {
      if (mounted) {
        setState(() => _isExtractingPhoto = false);
      }
    }
  }

  Future<void> _pickFromHistory({required bool isSlotA}) async {
    final historyItems = context.read<HistoryViewModel>().items;
    if (historyItems.isEmpty) {
      ScaffoldMessenger.of(context).showSnackBar(
        const SnackBar(
          content: Text(
            'Geçmişinizde henüz kayıtlı analiz yok. Önce barkod girerek veya '
            'tarayarak karşılaştırabilirsiniz.',
          ),
        ),
      );
      return;
    }

    final chosen = await showModalBottomSheet<AnalysisResult>(
      context: context,
      isScrollControlled: true,
      showDragHandle: true,
      builder: (sheetCtx) => DraggableScrollableSheet(
        expand: false,
        initialChildSize: 0.65,
        minChildSize: 0.4,
        maxChildSize: 0.9,
        builder: (_, scrollController) => Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Padding(
              padding: const EdgeInsets.fromLTRB(16, 0, 16, 8),
              child: Text(
                'Geçmiş Analizlerden Seç (${isSlotA ? 'Ürün A' : 'Ürün B'})',
                style: Theme.of(sheetCtx).textTheme.titleMedium?.copyWith(
                  fontWeight: FontWeight.w700,
                ),
              ),
            ),
            Expanded(
              child: ListView.separated(
                controller: scrollController,
                itemCount: historyItems.length,
                separatorBuilder: (_, _) => const Divider(height: 1),
                itemBuilder: (_, idx) {
                  final entry = historyItems[idx];
                  return ListTile(
                    title: Text(
                      entry.productName,
                      style: const TextStyle(fontWeight: FontWeight.w600),
                    ),
                    subtitle: Text(
                      [
                        if (entry.brand != null) entry.brand!,
                        entry.inputType.labelTr,
                        entry.createdAtTr,
                      ].join(' · '),
                    ),
                    trailing: StatusChip(status: entry.overallStatus),
                    onTap: () => Navigator.of(sheetCtx).pop(entry),
                  );
                },
              ),
            ),
          ],
        ),
      ),
    );

    if (!mounted || chosen == null) return;
    final item = CompareItemInput.fromAnalysis(chosen);
    setState(() {
      if (isSlotA) {
        _productA = item;
        _barcodeControllerA.text = chosen.barcode ?? '';
      } else {
        _productB = item;
        _barcodeControllerB.text = chosen.barcode ?? '';
      }
      _errorMessage = null;
    });
  }

  Future<void> _runCompare() async {
    final itemA = _effectiveItem(_productA, _barcodeControllerA);
    final itemB = _effectiveItem(_productB, _barcodeControllerB);

    if (itemA == null || itemB == null) {
      setState(() {
        _errorMessage =
            'Karşılaştırma için hem Ürün A hem de Ürün B için geçerli bir '
            'barkod (8–14 hane) girin veya geçmişten seçin.';
      });
      return;
    }

    setState(() {
      _productA = itemA;
      _productB = itemB;
      _isComparing = true;
      _errorMessage = null;
    });

    try {
      final repo = context.read<ProductRepository>();
      final restrictions = context.read<ProfileViewModel>().restrictions;
      final response = await repo.compareProducts(
        productA: itemA,
        productB: itemB,
        restrictions: restrictions,
      );
      if (!mounted) return;
      unawaited(context.read<EntitlementViewModel>().refresh(silent: true));
      setState(() {
        _result = response;
        if (!response.hasBothPackNutrition) {
          _showPerPack = false;
        }
      });
    } on ApiException catch (e) {
      if (!mounted) return;
      if (e.isQuotaExceeded) {
        unawaited(context.read<EntitlementViewModel>().refresh(silent: true));
        setState(() => _errorMessage = e.message);
        await showPaywallScreen(context, triggerReason: e.message);
        return;
      }
      setState(() => _errorMessage = e.message);
    } catch (_) {
      if (!mounted) return;
      setState(() {
        _errorMessage =
            'Ürünler karşılaştırılırken beklenmeyen bir hata oluştu.';
      });
    } finally {
      if (mounted) {
        setState(() => _isComparing = false);
      }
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
        title: const Text('Serbest 2 Ürün Karşılaştır'),
        actions: [
          IconButton(
            tooltip: 'Ürün A ve Ürün B\'yi yer değiştir',
            icon: const Icon(Icons.swap_vert),
            onPressed: _isComparing ? null : _swapSlots,
          ),
        ],
      ),
      body: ListView(
        padding: const EdgeInsets.fromLTRB(20, 10, 20, 28),
        children: [
          Container(
            padding: const EdgeInsets.all(14),
            decoration: BoxDecoration(
              color: AppTheme.accentFor(context).withValues(alpha: 0.12),
              borderRadius: BorderRadius.circular(18),
              border: Border.all(
                color: AppTheme.accentFor(context).withValues(alpha: 0.28),
              ),
            ),
            child: Row(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Container(
                  padding: const EdgeInsets.all(8),
                  decoration: BoxDecoration(
                    color: theme.colorScheme.surfaceContainerLow,
                    borderRadius: BorderRadius.circular(12),
                  ),
                  child: Icon(
                    Icons.compare_arrows_rounded,
                    color: AppTheme.accentFor(context),
                    size: 20,
                  ),
                ),
                const SizedBox(width: 10),
                Expanded(
                  child: Text(
                    'Sabit bir kategoriye bağlı kalmadan elindeki herhangi iki ürünü '
                    '(barkod, etiket fotoğrafı veya geçmiş) profilindeki '
                    '$restrictionCount kısıtlamayla yan yana kıyasla.',
                    style: theme.textTheme.bodySmall?.copyWith(
                      color: theme.colorScheme.onSurface,
                    ),
                  ),
                ),
              ],
            ),
          ),
          const SizedBox(height: 12),

          _SlotCard(
            slotTitle: 'Ürün A',
            selected: _productA,
            barcodeController: _barcodeControllerA,
            enabled: !_isComparing && !_isExtractingPhoto,
            onClear: () => setState(() {
              _productA = null;
              _barcodeControllerA.clear();
              _result = null;
            }),
            onScanCamera: () => _scanBarcodeForSlot(isSlotA: true),
            onScanPhoto: () => _captureLabelPhotoForSlot(isSlotA: true),
            onPickHistory: () => _pickFromHistory(isSlotA: true),
            onBarcodeChanged: () {
              if (_productA != null) {
                setState(() => _productA = null);
              }
            },
          ),
          const SizedBox(height: 10),

          _SlotCard(
            slotTitle: 'Ürün B',
            selected: _productB,
            barcodeController: _barcodeControllerB,
            enabled: !_isComparing && !_isExtractingPhoto,
            onClear: () => setState(() {
              _productB = null;
              _barcodeControllerB.clear();
              _result = null;
            }),
            onScanCamera: () => _scanBarcodeForSlot(isSlotA: false),
            onScanPhoto: () => _captureLabelPhotoForSlot(isSlotA: false),
            onPickHistory: () => _pickFromHistory(isSlotA: false),
            onBarcodeChanged: () {
              if (_productB != null) {
                setState(() => _productB = null);
              }
            },
          ),
          const SizedBox(height: 14),

          SizedBox(
            width: double.infinity,
            child: FilledButton.icon(
              onPressed: (_isComparing || _isExtractingPhoto)
                  ? null
                  : _runCompare,
              icon: (_isComparing || _isExtractingPhoto)
                  ? const SizedBox(
                      width: 18,
                      height: 18,
                      child: CircularProgressIndicator(strokeWidth: 2),
                    )
                  : const Icon(Icons.compare_arrows),
              label: Text(
                _isExtractingPhoto
                    ? 'Etiket fotoğrafı okunuyor...'
                    : _isComparing
                    ? 'Karşılaştırılıyor...'
                    : 'Yan Yana Karşılaştır',
              ),
            ),
          ),
          const SizedBox(height: 16),

          if (_isComparing)
            const Padding(
              padding: EdgeInsets.symmetric(vertical: 24),
              child: LoadingView(
                message: 'İki ürün kural motoru ve besin farklarıyla kıyaslanıyor...',
              ),
            )
          else if (_errorMessage != null)
            ErrorView(
              message: _errorMessage!,
              onRetry: _runCompare,
            )
          else if (_result != null)
            ..._buildResultWidgets(context, theme, _result!),
        ],
      ),
    );
  }

  List<Widget> _buildResultWidgets(
    BuildContext context,
    ThemeData theme,
    DirectComparisonResult res,
  ) {
    final a = res.productA;
    final b = res.productB;
    final canPackToggle = res.unitsCompatible && res.hasBothPackNutrition;
    final usePack = _showPerPack && canPackToggle;

    final nutA = usePack ? a.packNutrition : a.nutrition;
    final nutB = usePack ? b.packNutrition : b.nutrition;
    final diff = res.unitsCompatible
        ? (usePack ? res.packNutritionDiffBMinusA : res.nutritionDiffBMinusA)
        : null;

    final basisLabel = usePack
        ? '${a.packLabelTr ?? '1 Paket'} vs ${b.packLabelTr ?? '1 Paket'}'
        : (res.comparisonBasis?.labelTr ?? 'Farklı / eksik ölçü temeli');

    final rows = <(String, double?, double?, double?, String, bool)>[
      ('Enerji', nutA?.energyKcal, nutB?.energyKcal, diff?.energyKcal, 'kcal', true),
      ('Yağ', nutA?.fatG, nutB?.fatG, diff?.fatG, 'g', true),
      (
        'Doymuş yağ',
        nutA?.saturatedFatG,
        nutB?.saturatedFatG,
        diff?.saturatedFatG,
        'g',
        true,
      ),
      (
        'Karbonhidrat',
        nutA?.carbohydratesG,
        nutB?.carbohydratesG,
        diff?.carbohydratesG,
        'g',
        true,
      ),
      ('Şeker', nutA?.sugarsG, nutB?.sugarsG, diff?.sugarsG, 'g', true),
      ('Lif', nutA?.fiberG, nutB?.fiberG, diff?.fiberG, 'g', false),
      ('Protein', nutA?.proteinG, nutB?.proteinG, diff?.proteinG, 'g', false),
      ('Tuz', nutA?.saltG, nutB?.saltG, diff?.saltG, 'g', true),
    ];

    final absentInB = res.ingredientDiffBVsA?.absentInCandidateTr ?? const [];
    final absentInA = res.ingredientDiffAVsB?.absentInCandidateTr ?? const [];

    return [
      // 1. Kısıtlama ve veri kalitesi özeti (yan yana 2 kart)
      Row(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Expanded(child: _ProductOverviewCard(tag: 'A', item: a)),
          const SizedBox(width: 10),
          Expanded(child: _ProductOverviewCard(tag: 'B', item: b)),
        ],
      ),
      const SizedBox(height: 14),

      // 2. Birim uyumu + Besin değerleri tablosu
      Card(
        child: Padding(
          padding: const EdgeInsets.all(14),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Text(
                'Besin & Katkı Karşılaştırması',
                style: theme.textTheme.titleMedium?.copyWith(
                  fontWeight: FontWeight.w700,
                ),
              ),
              const SizedBox(height: 4),
              Text(
                res.unitCompatibilityNoteTr,
                style: theme.textTheme.bodySmall?.copyWith(
                  color: res.unitsCompatible
                      ? theme.colorScheme.onSurfaceVariant
                      : theme.colorScheme.error,
                ),
              ),
              if (canPackToggle) ...[
                const SizedBox(height: 10),
                SegmentedButton<bool>(
                  style: const ButtonStyle(
                    visualDensity: VisualDensity.compact,
                  ),
                  segments: [
                    ButtonSegment(
                      value: false,
                      label: Text(res.comparisonBasis?.labelTr ?? '100 g/ml'),
                    ),
                    const ButtonSegment(value: true, label: Text('1 Paket')),
                  ],
                  selected: {_showPerPack},
                  onSelectionChanged: (s) =>
                      setState(() => _showPerPack = s.first),
                ),
              ],
              const SizedBox(height: 10),
              Text(
                'Gösterim: $basisLabel',
                style: theme.textTheme.labelSmall?.copyWith(
                  color: theme.colorScheme.onSurfaceVariant,
                ),
              ),
              const SizedBox(height: 8),

              // Tablo başlığı
              Container(
                padding: const EdgeInsets.symmetric(
                  horizontal: 8,
                  vertical: 8,
                ),
                decoration: BoxDecoration(
                  color: theme.colorScheme.surfaceContainerHighest,
                  borderRadius: BorderRadius.circular(8),
                ),
                child: Row(
                  children: [
                    const Expanded(
                      flex: 3,
                      child: Text(
                        'Öğe',
                        style: TextStyle(
                          fontWeight: FontWeight.w700,
                          fontSize: 12,
                        ),
                      ),
                    ),
                    Expanded(
                      flex: 2,
                      child: Text(
                        'A: ${a.shortLabel}',
                        textAlign: TextAlign.right,
                        maxLines: 2,
                        overflow: TextOverflow.ellipsis,
                        style: const TextStyle(
                          fontWeight: FontWeight.w700,
                          fontSize: 11,
                        ),
                      ),
                    ),
                    Expanded(
                      flex: 2,
                      child: Text(
                        'B: ${b.shortLabel}',
                        textAlign: TextAlign.right,
                        maxLines: 2,
                        overflow: TextOverflow.ellipsis,
                        style: TextStyle(
                          fontWeight: FontWeight.w700,
                          fontSize: 11,
                          color: theme.colorScheme.primary,
                        ),
                      ),
                    ),
                    const Expanded(
                      flex: 2,
                      child: Text(
                        'B − A',
                        textAlign: TextAlign.right,
                        style: TextStyle(
                          fontWeight: FontWeight.w700,
                          fontSize: 11,
                        ),
                      ),
                    ),
                  ],
                ),
              ),

              if (res.hasAnyNutrition)
                for (final (label, vA, vB, dVal, unit, lowerBetter) in rows)
                  if (vA != null || vB != null)
                    _tableRow(
                      theme: theme,
                      label: label,
                      valA: vA != null ? '${_fmt(vA)} $unit' : '—',
                      valB: vB != null ? '${_fmt(vB)} $unit' : '—',
                      diffText: res.unitsCompatible
                          ? _signedDiff(dVal, unit)
                          : '—',
                      diffColor: res.unitsCompatible
                          ? _diffColor(dVal, lowerBetter, theme)
                          : theme.colorScheme.onSurfaceVariant,
                    ),

              _tableRow(
                theme: theme,
                label: 'Katkı (E-kod)',
                valA: '${a.additiveCount}',
                valB: '${b.additiveCount}',
                diffText: _signedDiff(
                  (b.additiveCount - a.additiveCount).toDouble(),
                  '',
                ),
                diffColor: _diffColor(
                  (b.additiveCount - a.additiveCount).toDouble(),
                  true,
                  theme,
                ),
              ),
              _tableRow(
                theme: theme,
                label: 'İçerik sayısı',
                valA: '${a.ingredientsCount}',
                valB: '${b.ingredientsCount}',
                diffText: _signedDiff(
                  (b.ingredientsCount - a.ingredientsCount).toDouble(),
                  '',
                ),
                diffColor: theme.colorScheme.onSurfaceVariant,
              ),
            ],
          ),
        ),
      ),
      const SizedBox(height: 14),

      // 3. Simetrik içerik / katkı farkları
      if (absentInB.isNotEmpty || absentInA.isNotEmpty) ...[
        Card(
          child: Padding(
            padding: const EdgeInsets.all(14),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text(
                  'Deterministik İçerik & Katkı Farkları',
                  style: theme.textTheme.titleMedium?.copyWith(
                    fontWeight: FontWeight.w700,
                  ),
                ),
                if (absentInB.isNotEmpty) ...[
                  const SizedBox(height: 10),
                  Text(
                    'B (${b.shortLabel}) ürününde olmayanlar:',
                    style: theme.textTheme.labelLarge?.copyWith(
                      fontWeight: FontWeight.w700,
                    ),
                  ),
                  const SizedBox(height: 6),
                  Wrap(
                    spacing: 6,
                    runSpacing: 6,
                    children: [
                      for (final label in absentInB)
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
                if (absentInA.isNotEmpty) ...[
                  const SizedBox(height: 12),
                  Text(
                    'A (${a.shortLabel}) ürününde olmayanlar:',
                    style: theme.textTheme.labelLarge?.copyWith(
                      fontWeight: FontWeight.w700,
                    ),
                  ),
                  const SizedBox(height: 6),
                  Wrap(
                    spacing: 6,
                    runSpacing: 6,
                    children: [
                      for (final label in absentInA)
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
              ],
            ),
          ),
        ),
        const SizedBox(height: 14),
      ],

      DisclaimerCard(text: res.disclaimerTr),
    ];
  }

  Widget _tableRow({
    required ThemeData theme,
    required String label,
    required String valA,
    required String valB,
    required String diffText,
    required Color diffColor,
  }) {
    return Container(
      padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 8),
      decoration: BoxDecoration(
        border: Border(
          bottom: BorderSide(
            color: theme.colorScheme.outlineVariant.withValues(alpha: 0.4),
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
              valA,
              textAlign: TextAlign.right,
              style: theme.textTheme.bodySmall,
            ),
          ),
          Expanded(
            flex: 2,
            child: Text(
              valB,
              textAlign: TextAlign.right,
              style: theme.textTheme.bodySmall?.copyWith(
                fontWeight: FontWeight.w700,
              ),
            ),
          ),
          Expanded(
            flex: 2,
            child: Text(
              diffText,
              textAlign: TextAlign.right,
              style: theme.textTheme.bodySmall?.copyWith(
                fontWeight: FontWeight.w700,
                color: diffColor,
              ),
            ),
          ),
        ],
      ),
    );
  }
}

class _SlotCard extends StatelessWidget {
  const _SlotCard({
    required this.slotTitle,
    required this.selected,
    required this.barcodeController,
    required this.enabled,
    required this.onClear,
    required this.onScanCamera,
    required this.onScanPhoto,
    required this.onPickHistory,
    required this.onBarcodeChanged,
  });

  final String slotTitle;
  final CompareItemInput? selected;
  final TextEditingController barcodeController;
  final bool enabled;
  final VoidCallback onClear;
  final VoidCallback onScanCamera;
  final VoidCallback onScanPhoto;
  final VoidCallback onPickHistory;
  final VoidCallback onBarcodeChanged;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final hasNonBarcodeSelection =
        selected != null &&
        (selected!.barcode == null || selected!.barcode!.isEmpty);

    final isSlotA = slotTitle.trim().endsWith('A');
    final badgeFg = isSlotA
        ? AppTheme.accentFor(context)
        : AppTheme.warningFor(context);
    final badgeBg = badgeFg.withValues(alpha: 0.16);

    return Card(
      child: Padding(
        padding: const EdgeInsets.all(14),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Row(
              children: [
                Container(
                  width: 26,
                  height: 26,
                  alignment: Alignment.center,
                  decoration: BoxDecoration(
                    color: badgeBg,
                    borderRadius: BorderRadius.circular(8),
                  ),
                  child: Text(
                    isSlotA ? 'A' : 'B',
                    style: theme.textTheme.labelMedium?.copyWith(
                      color: badgeFg,
                      fontWeight: FontWeight.w800,
                    ),
                  ),
                ),
                const SizedBox(width: 8),
                Text(
                  slotTitle,
                  style: theme.textTheme.titleSmall?.copyWith(
                    fontWeight: FontWeight.w800,
                  ),
                ),
                const Spacer(),
                TextButton.icon(
                  style: TextButton.styleFrom(
                    visualDensity: VisualDensity.compact,
                    padding: const EdgeInsets.symmetric(horizontal: 6),
                  ),
                  onPressed: enabled ? onScanCamera : null,
                  icon: const Icon(Icons.qr_code_scanner, size: 16),
                  label: const Text('Barkod'),
                ),
                TextButton.icon(
                  style: TextButton.styleFrom(
                    visualDensity: VisualDensity.compact,
                    padding: const EdgeInsets.symmetric(horizontal: 6),
                  ),
                  onPressed: enabled ? onScanPhoto : null,
                  icon: const Icon(Icons.document_scanner_outlined, size: 16),
                  label: const Text('Fotoğraf'),
                ),
                TextButton.icon(
                  style: TextButton.styleFrom(
                    visualDensity: VisualDensity.compact,
                    padding: const EdgeInsets.symmetric(horizontal: 6),
                  ),
                  onPressed: enabled ? onPickHistory : null,
                  icon: const Icon(Icons.history, size: 16),
                  label: const Text('Geçmiş'),
                ),
              ],
            ),
            if (selected != null &&
                (hasNonBarcodeSelection ||
                    (selected!.name != null &&
                        selected!.name!.trim().isNotEmpty))) ...[
              Container(
                padding: const EdgeInsets.symmetric(
                  horizontal: 10,
                  vertical: 8,
                ),
                decoration: BoxDecoration(
                  color: theme.colorScheme.primaryContainer.withValues(
                    alpha: 0.45,
                  ),
                  borderRadius: BorderRadius.circular(10),
                ),
                child: Row(
                  children: [
                    Expanded(
                      child: Column(
                        crossAxisAlignment: CrossAxisAlignment.start,
                        children: [
                          Text(
                            selected!.displayTitle,
                            style: theme.textTheme.bodyMedium?.copyWith(
                              fontWeight: FontWeight.w700,
                            ),
                          ),
                          if (selected!.displaySubtitle != null)
                            Text(
                              selected!.displaySubtitle!,
                              style: theme.textTheme.bodySmall?.copyWith(
                                color: theme.colorScheme.onSurfaceVariant,
                              ),
                            ),
                        ],
                      ),
                    ),
                    IconButton(
                      tooltip: 'Temizle',
                      icon: const Icon(Icons.close, size: 18),
                      onPressed: enabled ? onClear : null,
                    ),
                  ],
                ),
              ),
            ] else
              TextField(
                controller: barcodeController,
                enabled: enabled,
                keyboardType: TextInputType.number,
                onChanged: (_) => onBarcodeChanged(),
                decoration: const InputDecoration(
                  isDense: true,
                  labelText: 'Barkod girin (ör. 86903103 veya 3017620422003)',
                ),
              ),
          ],
        ),
      ),
    );
  }
}

class _ProductOverviewCard extends StatelessWidget {
  const _ProductOverviewCard({
    required this.tag,
    required this.item,
  });

  final String tag;
  final ComparedProductSummary item;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    return Card(
      child: Padding(
        padding: const EdgeInsets.all(12),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Text(
              'Ürün $tag',
              style: theme.textTheme.labelMedium?.copyWith(
                color: theme.colorScheme.primary,
                fontWeight: FontWeight.w700,
              ),
            ),
            const SizedBox(height: 2),
            Text(
              item.name,
              maxLines: 2,
              overflow: TextOverflow.ellipsis,
              style: theme.textTheme.titleSmall?.copyWith(
                fontWeight: FontWeight.w700,
              ),
            ),
            if (item.brand != null)
              Text(
                item.brand!,
                maxLines: 1,
                overflow: TextOverflow.ellipsis,
                style: theme.textTheme.bodySmall?.copyWith(
                  color: theme.colorScheme.onSurfaceVariant,
                ),
              ),
            const SizedBox(height: 8),
            StatusChip(status: item.overallStatus),
            if (item.findings.isNotEmpty) ...[
              const SizedBox(height: 6),
              for (final f in item.findings.take(3))
                Text(
                  '• ${f.restrictionNameTr}',
                  style: theme.textTheme.labelSmall?.copyWith(
                    color: theme.colorScheme.error,
                    fontWeight: FontWeight.w600,
                  ),
                ),
            ],
            const SizedBox(height: 8),
            Wrap(
              spacing: 4,
              runSpacing: 4,
              children: [
                SourceChip(source: item.source),
                DataQualityBadge(
                  prefix: 'İçerik',
                  level: item.dataQuality.ingredients,
                ),
                if (item.scores?.nutriScoreGrade != null)
                  Chip(
                    visualDensity: VisualDensity.compact,
                    label: Text('Nutri ${item.scores!.nutriScoreGrade}'),
                  ),
              ],
            ),
          ],
        ),
      ),
    );
  }
}

String _fmt(double v) =>
    v == v.roundToDouble() ? v.toInt().toString() : v.toStringAsFixed(1);

String _signedDiff(double? val, String unit) {
  if (val == null) return '—';
  if (val == 0) return '0';
  final sign = val > 0 ? '+' : '';
  final suffix = unit.isEmpty ? '' : ' $unit';
  return '$sign${_fmt(val)}$suffix';
}

Color _diffColor(double? val, bool lowerIsBetter, ThemeData theme) {
  if (val == null || val == 0) return theme.colorScheme.onSurfaceVariant;
  final favorable = lowerIsBetter ? val < 0 : val > 0;
  return favorable
      ? const Color(0xFF137333)
      : theme.colorScheme.onSurfaceVariant;
}
