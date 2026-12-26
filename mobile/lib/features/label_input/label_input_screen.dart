import 'dart:async';
import 'dart:typed_data';

import 'package:flutter/material.dart';
import 'package:provider/provider.dart';

import '../../config/router.dart';
import '../../core/api_exception.dart';
import '../../core/widgets/disclaimer_card.dart';
import '../../core/widgets/label_crop_screen.dart';
import '../../models/analysis_result.dart';
import '../../models/enums.dart';
import '../../models/ocr_extract_result.dart';
import '../../repositories/analysis_repository.dart';
import '../../repositories/ocr_repository.dart';
import '../../services/ocr_service.dart';
import '../history/history_view_model.dart';
import '../profile/profile_view_model.dart';
import '../subscription/entitlement_view_model.dart';
import '../subscription/paywall_screen.dart';

/// `LabelInputScreen` açılırken barkod ve ürün adını taşıyan rota parametresi.
class LabelInputArgs {
  const LabelInputArgs({
    this.startInPhotoMode = false,
    this.initialBarcode,
    this.initialProductName,
  });

  final bool startInPhotoMode;
  final String? initialBarcode;
  final String? initialProductName;
}

/// Etiket fotoğrafı ve manuel içerik girişi için ortak ekran.
///
/// Tasarım ve güvenlik ilkeleri:
/// 1. Kullanıcı tek karttan doğrudan fotoğraf çeker veya galeriden seçer;
///    zorunlu kırpma adımı yoktur (gerekirse önizleme üzerinden isteğe bağlı
///    olarak kırpıp yeniden okuyabilir).
/// 2. Arka planda önce sunucu tabanlı akıllı etiket okuma denenir (kişisel
///    kısıtlamalar asla gönderilmez); erişilemezse cihaz içi çevrimdışı okuma
///    sessizce devreye girer.
/// 3. Okunan metin düzenlenebilir kutuda gösterilir ve kullanıcı "Metni Onayla
///    ve Analiz Et" butonuna basmadan analize gönderilmez.
class LabelInputScreen extends StatefulWidget {
  const LabelInputScreen({
    super.key,
    this.startInPhotoMode = false,
    this.initialBarcode,
    this.initialProductName,
  });

  final bool startInPhotoMode;
  final String? initialBarcode;
  final String? initialProductName;

  @override
  State<LabelInputScreen> createState() => _LabelInputScreenState();
}

class _LabelInputScreenState extends State<LabelInputScreen> {
  late final TextEditingController _nameController;
  final TextEditingController _ingredientsController = TextEditingController();

  bool _isAnalyzing = false;
  bool _isReadingPhoto = false;
  bool _usedPhoto = false;
  bool _showingFullRawText = false;
  bool _nameAutoFilledFromPhoto = false;

  Uint8List? _originalPhotoBytes;
  Uint8List? _previewPhotoBytes;
  OcrSource _lastPhotoSource = OcrSource.camera;
  OcrCaptureResult? _lastOcrResult;
  VisionOcrResult? _lastVisionResult;
  String? _photoErrorMessage;
  String? _errorMessage;

  @override
  void initState() {
    super.initState();
    _nameController = TextEditingController(
      text: widget.initialProductName ?? '',
    );
  }

  @override
  void dispose() {
    _nameController.dispose();
    _ingredientsController.dispose();
    super.dispose();
  }

  void _fillSampleText({required String name, required String text}) {
    setState(() {
      _nameController.text = name;
      _ingredientsController.text = text;
      _usedPhoto = false;
      _nameAutoFilledFromPhoto = false;
      _originalPhotoBytes = null;
      _previewPhotoBytes = null;
      _lastOcrResult = null;
      _lastVisionResult = null;
      _showingFullRawText = false;
      _photoErrorMessage = null;
      _errorMessage = null;
    });
  }

  Future<void> _captureAndRead(OcrSource source) async {
    if (_isReadingPhoto || _isAnalyzing) return;

    setState(() {
      _isReadingPhoto = true;
      _photoErrorMessage = null;
      _errorMessage = null;
    });

    try {
      final ocrService = context.read<OcrService>();
      final picked = await ocrService.pickPhoto(source);
      if (!mounted || picked == null) return;

      _originalPhotoBytes = picked.bytes;
      _lastPhotoSource = source;

      await _extractFromBytes(
        picked.bytes,
        mimeType: picked.mimeType,
        source: source,
      );
    } on OcrException catch (e) {
      if (!mounted) return;
      setState(() => _photoErrorMessage = e.message);
    } catch (_) {
      if (!mounted) return;
      setState(() {
        _photoErrorMessage =
            'Fotoğraf okunurken beklenmeyen bir sorun oluştu. Tekrar '
            'deneyebilir veya içerik metnini aşağıya elle yazabilirsiniz.';
      });
    } finally {
      if (mounted) {
        setState(() => _isReadingPhoto = false);
      }
    }
  }

  Future<void> _cropAndReread() async {
    final sourceBytes = _originalPhotoBytes ?? _previewPhotoBytes;
    if (sourceBytes == null || _isReadingPhoto || _isAnalyzing) return;

    final cropped = await showLabelCropScreen(
      context,
      imageBytes: sourceBytes,
      title: 'Etiketi Kırp',
    );
    if (!mounted || cropped == null) return;

    setState(() {
      _isReadingPhoto = true;
      _photoErrorMessage = null;
      _errorMessage = null;
    });

    try {
      await _extractFromBytes(
        cropped.bytes,
        mimeType: cropped.mimeType,
        source: _lastPhotoSource,
      );
    } on OcrException catch (e) {
      if (!mounted) return;
      setState(() => _photoErrorMessage = e.message);
    } catch (_) {
      if (!mounted) return;
      setState(() {
        _photoErrorMessage =
            'Kırpılan alan okunamadı. Tekrar deneyebilir veya metni aşağıya '
            'elle yazabilirsiniz.';
      });
    } finally {
      if (mounted) {
        setState(() => _isReadingPhoto = false);
      }
    }
  }

  Future<void> _extractFromBytes(
    Uint8List bytes, {
    required String mimeType,
    required OcrSource source,
  }) async {
    final ocrService = context.read<OcrService>();
    final ocrRepo = context.read<OcrRepository>();

    try {
      final vision = await ocrRepo.extractLabel(
        imageBytes: bytes,
        mimeType: mimeType,
        mode: 'full_label',
      );
      if (!mounted) return;
      unawaited(context.read<EntitlementViewModel>().refresh(silent: true));

      if (!vision.hasIngredients && !vision.hasNutrition) {
        setState(() {
          _previewPhotoBytes = bytes;
          _lastVisionResult = vision;
          _lastOcrResult = null;
          _showingFullRawText = false;
          _photoErrorMessage =
              'Fotoğrafta okunabilir metin bulunamadı. Fotoğrafı kırpıp '
              'yeniden okuyabilir, daha net çekebilir veya metni aşağıya elle '
              'yazabilirsiniz.';
        });
        return;
      }

      setState(() {
        _previewPhotoBytes = bytes;
        _lastVisionResult = vision;
        _lastOcrResult = null;
        _usedPhoto = true;
        _showingFullRawText = false;
        if (vision.hasIngredients) {
          _ingredientsController.text = vision.ingredientsText!;
        }
        final suggestedName = vision.productName;
        if (suggestedName != null &&
            suggestedName.trim().isNotEmpty &&
            (_nameController.text.trim().isEmpty || _nameAutoFilledFromPhoto)) {
          _nameController.text = suggestedName.trim();
          _nameAutoFilledFromPhoto = true;
        }
        _photoErrorMessage = null;
      });
      return;
    } on ApiException catch (e) {
      if (!mounted) return;
      if (e.isQuotaExceeded) {
        unawaited(context.read<EntitlementViewModel>().refresh(silent: true));
        await showPaywallScreen(context, triggerReason: e.message);
        if (!mounted) return;
        // Kullanıcı Pro'ya geçmeden kapattıysa ücretsiz cihaz içi OCR yine devam edebilir
        if (ocrService.isSupported) {
          final fallback = await ocrService.recognizeBytes(
            bytes,
            source: source,
          );
          if (!mounted) return;
          if (fallback.hasReadableText) {
            setState(() {
              _previewPhotoBytes = bytes;
              _lastOcrResult = fallback;
              _lastVisionResult = null;
              _usedPhoto = true;
              _showingFullRawText = false;
              _ingredientsController.text = fallback.cleaned.suggestedText;
              _photoErrorMessage =
                  'Haftalık akıllı okuma kotanız dolduğu için ücretsiz cihaz içi '
                  'okuma kullanıldı. Metni kontrol edip analiz edebilirsiniz.';
            });
            return;
          }
        }
        setState(() => _photoErrorMessage = e.message);
        return;
      }
      // Akıllı servis erişilemezse cihaz içi çevrimdışı okumaya sessizce düş.
      if (ocrService.isSupported) {
        final fallback = await ocrService.recognizeBytes(
          bytes,
          source: source,
        );
        if (!mounted) return;

        if (!fallback.hasReadableText) {
          setState(() {
            _previewPhotoBytes = bytes;
            _lastOcrResult = fallback;
            _lastVisionResult = null;
            _showingFullRawText = false;
            _photoErrorMessage =
                'Fotoğrafta okunabilir metin bulunamadı. Etiketi kırpıp '
                'yeniden okuyabilir, daha aydınlık bir fotoğraf çekebilir '
                'veya metni aşağıya elle yazabilirsiniz.';
          });
          return;
        }

        setState(() {
          _previewPhotoBytes = bytes;
          _lastOcrResult = fallback;
          _lastVisionResult = null;
          _usedPhoto = true;
          _showingFullRawText = false;
          _ingredientsController.text = fallback.cleaned.suggestedText;
          final suggestedName = fallback.cleaned.suggestedProductName;
          if (suggestedName != null &&
              suggestedName.trim().isNotEmpty &&
              (_nameController.text.trim().isEmpty ||
                  _nameAutoFilledFromPhoto)) {
            _nameController.text = suggestedName.trim();
            _nameAutoFilledFromPhoto = true;
          }
          _photoErrorMessage = null;
        });
        return;
      }

      setState(() {
        _previewPhotoBytes = bytes;
        _photoErrorMessage =
            'Etiket okuma servisi şu an yanıt veremedi ve bu cihazda '
            'çevrimdışı okuma desteklenmiyor. İçerik metnini aşağıya elle '
            'yazabilir veya örnek etiketleri kullanabilirsiniz.';
      });
    }
  }

  void _toggleRawText() {
    final ocr = _lastOcrResult;
    if (ocr == null) return;
    setState(() {
      _showingFullRawText = !_showingFullRawText;
      _ingredientsController.text = _showingFullRawText
          ? ocr.cleaned.rawCleanedText
          : ocr.cleaned.suggestedText;
    });
  }

  void _clearPhotoPreview() {
    setState(() {
      _originalPhotoBytes = null;
      _previewPhotoBytes = null;
      _lastOcrResult = null;
      _lastVisionResult = null;
      _showingFullRawText = false;
      _photoErrorMessage = null;
    });
  }

  Future<void> _showZoomablePreview(Uint8List bytes) async {
    await showDialog<void>(
      context: context,
      builder: (dialogContext) => Dialog.fullscreen(
        child: Scaffold(
          appBar: AppBar(
            title: const Text('Etiket Fotoğrafı (Yakınlaştırılabilir)'),
            leading: IconButton(
              icon: const Icon(Icons.close),
              onPressed: () => Navigator.of(dialogContext).pop(),
            ),
          ),
          body: InteractiveViewer(
            minScale: 0.8,
            maxScale: 5.0,
            child: Center(
              child: Image.memory(bytes, fit: BoxFit.contain),
            ),
          ),
        ),
      ),
    );
  }

  DataQualityLevel _computeNutritionQuality(NutritionInfo? n) {
    if (n == null) return DataQualityLevel.insufficient;
    final core = [
      n.energyKcal,
      n.fatG,
      n.saturatedFatG,
      n.carbohydratesG,
      n.sugarsG,
      n.proteinG,
      n.saltG,
    ].where((v) => v != null).length;
    if (core >= 5) return DataQualityLevel.sufficient;
    if (core >= 2) return DataQualityLevel.partial;
    return DataQualityLevel.insufficient;
  }

  Future<void> _submitAnalysis() async {
    final text = _ingredientsController.text.trim();
    if (text.isEmpty) return;

    setState(() {
      _isAnalyzing = true;
      _errorMessage = null;
    });

    try {
      final restrictions = context.read<ProfileViewModel>().restrictions;
      final repo = context.read<AnalysisRepository>();
      final detectedBarcode = _lastVisionResult?.hasBarcode == true
          ? _lastVisionResult!.barcode!.trim()
          : null;
      final effectiveBarcode =
          (widget.initialBarcode != null &&
              widget.initialBarcode!.trim().isNotEmpty)
          ? widget.initialBarcode
          : detectedBarcode;
      var result = await repo.analyzeText(
        inputType: (_usedPhoto || widget.startInPhotoMode)
            ? AnalysisInputType.labelPhoto
            : AnalysisInputType.manual,
        ingredientsText: text,
        textConfirmedByUser: true,
        restrictions: restrictions,
        productName: _nameController.text.trim(),
        barcode: effectiveBarcode,
      );

      final vision = _lastVisionResult;
      if (vision != null) {
        result = result.copyWith(
          brand: vision.brand,
          nutrition: vision.nutritionPer100,
          nutritionQuality: vision.nutritionPer100 != null
              ? _computeNutritionQuality(vision.nutritionPer100)
              : null,
        );
      }

      if (!mounted) return;
      await context.read<HistoryViewModel>().addAnalysis(result);
      if (!mounted) return;
      await Navigator.of(context).pushNamed(
        AppRoutes.analysis,
        arguments: result,
      );
    } on ApiException catch (e) {
      if (!mounted) return;
      setState(() => _errorMessage = e.message);
    } catch (_) {
      if (!mounted) return;
      setState(() {
        _errorMessage = 'Analiz tamamlanamadı. Lütfen tekrar deneyin.';
      });
    } finally {
      if (mounted) {
        setState(() => _isAnalyzing = false);
      }
    }
  }

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final hasText = _ingredientsController.text.trim().isNotEmpty;
    final restrictionCount = context
        .watch<ProfileViewModel>()
        .restrictions
        .length;
    final busy = _isAnalyzing || _isReadingPhoto;
    final hasPreview =
        _lastVisionResult != null ||
        _lastOcrResult != null ||
        _previewPhotoBytes != null;

    return Scaffold(
      appBar: AppBar(
        title: Text(
          widget.startInPhotoMode
              ? 'Etiketi Fotoğrafla'
              : 'Manuel İçerik Girişi',
        ),
      ),
      body: ListView(
        padding: const EdgeInsets.all(16),
        children: [
          if (widget.initialBarcode != null &&
              widget.initialBarcode!.isNotEmpty) ...[
            Card(
              child: Padding(
                padding: const EdgeInsets.all(12),
                child: Row(
                  children: [
                    Icon(Icons.qr_code_2, color: theme.colorScheme.primary),
                    const SizedBox(width: 10),
                    Expanded(
                      child: Text(
                        'Barkod korundu: ${widget.initialBarcode}',
                        style: theme.textTheme.bodySmall?.copyWith(
                          fontWeight: FontWeight.w600,
                        ),
                      ),
                    ),
                  ],
                ),
              ),
            ),
            const SizedBox(height: 12),
          ],

          _buildPhotoCard(theme, busy: busy),
          const SizedBox(height: 12),

          if (hasPreview) ...[
            _buildPhotoPreviewCard(theme, busy: busy),
            const SizedBox(height: 12),
          ],

          if (_photoErrorMessage != null) ...[
            Card(
              color: theme.colorScheme.errorContainer,
              child: Padding(
                padding: const EdgeInsets.all(12),
                child: Row(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Icon(
                      Icons.error_outline,
                      size: 18,
                      color: theme.colorScheme.onErrorContainer,
                    ),
                    const SizedBox(width: 8),
                    Expanded(
                      child: Text(
                        _photoErrorMessage!,
                        style: theme.textTheme.bodySmall?.copyWith(
                          color: theme.colorScheme.onErrorContainer,
                        ),
                      ),
                    ),
                  ],
                ),
              ),
            ),
            const SizedBox(height: 12),
          ],

          // Hızlı test örnekleri
          Wrap(
            spacing: 8,
            runSpacing: 6,
            children: [
              ActionChip(
                label: const Text('Örnek: Bisküvi Etiketi'),
                onPressed: busy
                    ? null
                    : () => _fillSampleText(
                        name: 'Kakaolu Bisküvi',
                        text:
                            'İçindekiler: Buğday unu, şeker, bitkisel yağ (palm), '
                            'kakao (%4), emülgatör (soya lesitini, E322), '
                            'kabartıcı (sodyum bikarbonat). Eser miktarda fındık '
                            've süt içerebilir.',
                      ),
              ),
              ActionChip(
                label: const Text('Örnek: Hindistan Cevizi Sütlü Bar'),
                onPressed: busy
                    ? null
                    : () => _fillSampleText(
                        name: 'Hindistan Cevizi Sütlü Pirinç Barı',
                        text:
                            'Hindistan cevizi sütü, kakao yağı, pirinç unu, '
                            'hurma ezmesi, deniz tuzu.',
                      ),
              ),
            ],
          ),
          const SizedBox(height: 12),

          TextField(
            controller: _nameController,
            enabled: !busy,
            textCapitalization: TextCapitalization.words,
            onChanged: (_) => setState(() => _nameAutoFilledFromPhoto = false),
            decoration: InputDecoration(
              labelText: 'Ürün adı (geçmişte bu başlıkla görünür)',
              hintText: 'Örn. Kakaolu Bisküvi',
              suffixIcon: _nameController.text.isNotEmpty && !busy
                  ? IconButton(
                      tooltip: 'Ürün adını temizle',
                      icon: const Icon(Icons.close, size: 18),
                      onPressed: () {
                        setState(() {
                          _nameController.clear();
                          _nameAutoFilledFromPhoto = false;
                        });
                      },
                    )
                  : null,
            ),
          ),
          const SizedBox(height: 12),
          TextField(
            controller: _ingredientsController,
            enabled: !busy,
            minLines: 5,
            maxLines: 10,
            onChanged: (_) => setState(() {}),
            decoration: const InputDecoration(
              labelText: 'İçindekiler metni',
              hintText: 'Örn: Buğday unu, şeker, bitkisel yağ, kakao...',
              alignLabelWithHint: true,
            ),
          ),
          const SizedBox(height: 8),
          Row(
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
                  'Analiz öncesi yukarıdaki metinde hatalı harf veya eksik '
                  'yer varsa düzeltebilirsiniz.',
                  style: theme.textTheme.bodySmall?.copyWith(
                    color: theme.colorScheme.onSurfaceVariant,
                  ),
                ),
              ),
            ],
          ),

          if (_errorMessage != null) ...[
            const SizedBox(height: 10),
            Card(
              color: theme.colorScheme.errorContainer,
              child: Padding(
                padding: const EdgeInsets.all(12),
                child: Text(
                  _errorMessage!,
                  style: theme.textTheme.bodySmall?.copyWith(
                    color: theme.colorScheme.onErrorContainer,
                  ),
                ),
              ),
            ),
          ],

          const SizedBox(height: 14),
          FilledButton.icon(
            onPressed: hasText && !busy ? _submitAnalysis : null,
            icon: _isAnalyzing
                ? const SizedBox(
                    width: 18,
                    height: 18,
                    child: CircularProgressIndicator(strokeWidth: 2),
                  )
                : const Icon(Icons.analytics_outlined),
            label: Text(
              _isAnalyzing
                  ? 'Analiz ediliyor...'
                  : 'Metni Onayla ve Analiz Et ($restrictionCount kısıtlama)',
            ),
          ),
          const SizedBox(height: 16),
          const DisclaimerCard(),
        ],
      ),
    );
  }

  Widget _buildPhotoCard(ThemeData theme, {required bool busy}) {
    return Card(
      color: theme.colorScheme.primaryContainer.withValues(alpha: 0.35),
      child: Padding(
        padding: const EdgeInsets.all(14),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Row(
              children: [
                Icon(
                  Icons.photo_camera_outlined,
                  color: theme.colorScheme.primary,
                ),
                const SizedBox(width: 8),
                Expanded(
                  child: Text(
                    widget.startInPhotoMode
                        ? 'Etiketi Fotoğrafla'
                        : 'İstersen Fotoğraftan Otomatik Oku',
                    style: theme.textTheme.titleSmall?.copyWith(
                      fontWeight: FontWeight.w700,
                    ),
                  ),
                ),
              ],
            ),
            const SizedBox(height: 6),
            Text(
              'İçindekiler ve besin tablosunun fotoğrafını çekin; metni '
              'sizin için otomatik okuyalım. Kişisel kısıtlamalarınız '
              'paylaşılmaz.',
              style: theme.textTheme.bodySmall?.copyWith(
                color: theme.colorScheme.onSurfaceVariant,
              ),
            ),
            const SizedBox(height: 12),
            if (_isReadingPhoto)
              Row(
                children: [
                  const SizedBox(
                    width: 18,
                    height: 18,
                    child: CircularProgressIndicator(strokeWidth: 2),
                  ),
                  const SizedBox(width: 10),
                  Expanded(
                    child: Text(
                      'Etiket okunuyor...',
                      style: theme.textTheme.bodySmall,
                    ),
                  ),
                ],
              )
            else
              Row(
                children: [
                  Expanded(
                    child: FilledButton.icon(
                      onPressed: busy
                          ? null
                          : () => _captureAndRead(OcrSource.camera),
                      icon: const Icon(Icons.photo_camera_outlined, size: 18),
                      label: const Text('Fotoğraf Çek'),
                    ),
                  ),
                  const SizedBox(width: 10),
                  Expanded(
                    child: FilledButton.tonalIcon(
                      onPressed: busy
                          ? null
                          : () => _captureAndRead(OcrSource.gallery),
                      icon: const Icon(Icons.photo_library_outlined, size: 18),
                      label: const Text('Galeriden Seç'),
                    ),
                  ),
                ],
              ),
          ],
        ),
      ),
    );
  }

  Widget _buildPhotoPreviewCard(ThemeData theme, {required bool busy}) {
    final vision = _lastVisionResult;
    final ocr = _lastOcrResult;
    final previewBytes =
        _previewPhotoBytes ?? vision?.previewBytes ?? ocr?.previewBytes;
    final nut = vision?.nutritionPer100;

    final bool hasAnyText;
    final String headerTitle;
    if (vision != null) {
      hasAnyText = vision.hasIngredients || vision.hasNutrition;
      headerTitle = !hasAnyText
          ? 'Seçilen Fotoğraf (Metin Okunamadı)'
          : (vision.hasIngredients && vision.hasNutrition)
          ? 'İçindekiler ve besin tablosu okundu'
          : vision.hasNutrition
          ? 'Besin tablosu okundu'
          : 'İçindekiler okundu';
    } else if (ocr != null) {
      hasAnyText = !ocr.cleaned.isEmpty;
      headerTitle = !hasAnyText
          ? 'Seçilen Fotoğraf (Metin Okunamadı)'
          : ocr.cleaned.foundIngredientsHeader
          ? 'İçindekiler bölümü otomatik ayrıştırıldı'
          : 'Fotoğraftaki metin okundu';
    } else {
      hasAnyText = false;
      headerTitle = 'Seçilen Fotoğraf';
    }

    final warnings = <String>[
      ...?vision?.confidenceNotesTr,
      ...?ocr?.cleaned.suspiciousHints,
    ];

    final hasAlternativeRaw =
        ocr != null &&
        ocr.cleaned.foundIngredientsHeader &&
        ocr.cleaned.rawCleanedText != ocr.cleaned.suggestedText;

    return Card(
      child: Padding(
        padding: const EdgeInsets.all(12),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Row(
              children: [
                Icon(
                  hasAnyText
                      ? Icons.check_circle_outline
                      : Icons.image_not_supported_outlined,
                  size: 18,
                  color: hasAnyText
                      ? theme.colorScheme.primary
                      : theme.colorScheme.error,
                ),
                const SizedBox(width: 8),
                Expanded(
                  child: Text(
                    headerTitle,
                    style: theme.textTheme.labelLarge?.copyWith(
                      fontWeight: FontWeight.w700,
                    ),
                  ),
                ),
                IconButton(
                  tooltip: 'Önizlemeyi kapat',
                  visualDensity: VisualDensity.compact,
                  onPressed: busy ? null : _clearPhotoPreview,
                  icon: const Icon(Icons.close, size: 18),
                ),
              ],
            ),
            if (vision != null &&
                (vision.brand != null ||
                    vision.quantity?.displayText != null ||
                    vision.hasBarcode)) ...[
              const SizedBox(height: 4),
              Text(
                [
                  if (vision.brand != null) 'Marka: ${vision.brand}',
                  if (vision.quantity?.displayText != null)
                    'Miktar: ${vision.quantity!.displayText}',
                  if (vision.hasBarcode) 'Barkod: ${vision.barcode!.trim()}',
                ].join(' · '),
                style: theme.textTheme.bodySmall?.copyWith(
                  color: theme.colorScheme.onSurfaceVariant,
                ),
              ),
            ],
            if (previewBytes != null) ...[
              const SizedBox(height: 8),
              GestureDetector(
                onTap: () => _showZoomablePreview(previewBytes),
                child: Stack(
                  children: [
                    ClipRRect(
                      borderRadius: BorderRadius.circular(10),
                      child: SizedBox(
                        width: double.infinity,
                        height: 145,
                        child: Image.memory(
                          previewBytes,
                          fit: BoxFit.cover,
                        ),
                      ),
                    ),
                    Positioned(
                      right: 8,
                      bottom: 8,
                      child: Container(
                        padding: const EdgeInsets.symmetric(
                          horizontal: 10,
                          vertical: 5,
                        ),
                        decoration: BoxDecoration(
                          color: Colors.black.withValues(alpha: 0.65),
                          borderRadius: BorderRadius.circular(20),
                        ),
                        child: const Row(
                          mainAxisSize: MainAxisSize.min,
                          children: [
                            Icon(Icons.zoom_in, size: 16, color: Colors.white),
                            SizedBox(width: 4),
                            Text(
                              'Karşılaştırmak için büyüt',
                              style: TextStyle(
                                color: Colors.white,
                                fontSize: 12,
                              ),
                            ),
                          ],
                        ),
                      ),
                    ),
                  ],
                ),
              ),
            ],
            if (nut != null) ...[
              const SizedBox(height: 10),
              Container(
                width: double.infinity,
                padding: const EdgeInsets.all(10),
                decoration: BoxDecoration(
                  color: theme.colorScheme.surfaceContainerHighest.withValues(
                    alpha: 0.6,
                  ),
                  borderRadius: BorderRadius.circular(10),
                ),
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text(
                      'Okunan Besin Tablosu (${nut.basis.labelTr})',
                      style: theme.textTheme.labelMedium?.copyWith(
                        fontWeight: FontWeight.w700,
                      ),
                    ),
                    const SizedBox(height: 4),
                    Text(
                      [
                        if (nut.energyKcal != null)
                          'Enerji ${nut.energyKcal!.toStringAsFixed(0)} kcal',
                        if (nut.fatG != null) 'Yağ ${nut.fatG} g',
                        if (nut.saturatedFatG != null)
                          'Doymuş yağ ${nut.saturatedFatG} g',
                        if (nut.carbohydratesG != null)
                          'Karb ${nut.carbohydratesG} g',
                        if (nut.sugarsG != null) 'Şeker ${nut.sugarsG} g',
                        if (nut.proteinG != null) 'Protein ${nut.proteinG} g',
                        if (nut.saltG != null) 'Tuz ${nut.saltG} g',
                      ].join(' · '),
                      style: theme.textTheme.bodySmall,
                    ),
                  ],
                ),
              ),
            ],
            if (warnings.isNotEmpty) ...[
              const SizedBox(height: 8),
              for (final note in warnings)
                Padding(
                  padding: const EdgeInsets.only(top: 4),
                  child: Row(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      const Icon(
                        Icons.warning_amber_rounded,
                        size: 16,
                        color: Color(0xFFB45309),
                      ),
                      const SizedBox(width: 6),
                      Expanded(
                        child: Text(
                          note,
                          style: theme.textTheme.bodySmall?.copyWith(
                            color: const Color(0xFF92400E),
                          ),
                        ),
                      ),
                    ],
                  ),
                ),
            ],
            if ((_originalPhotoBytes != null || previewBytes != null) ||
                hasAlternativeRaw) ...[
              const SizedBox(height: 8),
              Wrap(
                spacing: 8,
                runSpacing: 4,
                children: [
                  if (_originalPhotoBytes != null || previewBytes != null)
                    OutlinedButton.icon(
                      style: OutlinedButton.styleFrom(
                        visualDensity: VisualDensity.compact,
                      ),
                      onPressed: busy ? null : _cropAndReread,
                      icon: const Icon(Icons.crop, size: 16),
                      label: const Text('Kırp ve Yeniden Oku'),
                    ),
                  if (hasAlternativeRaw)
                    TextButton.icon(
                      style: TextButton.styleFrom(
                        visualDensity: VisualDensity.compact,
                      ),
                      onPressed: busy ? null : _toggleRawText,
                      icon: Icon(
                        _showingFullRawText
                            ? Icons.filter_alt_outlined
                            : Icons.notes_outlined,
                        size: 16,
                      ),
                      label: Text(
                        _showingFullRawText
                            ? 'Sadece İçindekiler Bölümünü Kullan'
                            : 'Tüm Okunan Ham Metni Yükle',
                      ),
                    ),
                ],
              ),
            ],
          ],
        ),
      ),
    );
  }
}
