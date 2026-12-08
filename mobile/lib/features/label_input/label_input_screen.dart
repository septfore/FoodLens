import 'dart:typed_data';

import 'package:flutter/material.dart';
import 'package:provider/provider.dart';

import '../../config/router.dart';
import '../../core/api_exception.dart';
import '../../core/widgets/disclaimer_card.dart';
import '../../models/enums.dart';
import '../../repositories/analysis_repository.dart';
import '../../services/ocr_service.dart';
import '../history/history_view_model.dart';
import '../profile/profile_view_model.dart';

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

/// Etiket fotoğrafı (cihaz içi ML Kit OCR) ve manuel içerik girişi için ortak
/// ekran.
///
/// Tasarım ve güvenlik gereği:
/// 1. Fotoğraf hiçbir sunucuya gönderilmez; metin Google ML Kit ile cihazda
///    okunur.
/// 2. Okunan veya yapıştırılan metin kullanıcı tarafından kontrol edilip
///    onaylanmadan analize gönderilmez (`_confirmedByUser` zorunludur).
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

  bool _confirmedByUser = false;
  bool _isAnalyzing = false;
  bool _isReadingOcr = false;
  bool _usedOcr = false;
  bool _showingFullRawOcr = false;
  bool _nameAutoFilledFromOcr = false;
  OcrCaptureResult? _lastOcrResult;
  String? _ocrErrorMessage;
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
      _confirmedByUser = false;
      _usedOcr = false;
      _lastOcrResult = null;
      _showingFullRawOcr = false;
      _ocrErrorMessage = null;
      _errorMessage = null;
    });
  }

  Future<void> _runOcr(OcrSource source) async {
    if (_isReadingOcr || _isAnalyzing) return;

    setState(() {
      _isReadingOcr = true;
      _ocrErrorMessage = null;
      _errorMessage = null;
    });

    try {
      final ocrService = context.read<OcrService>();
      final result = await ocrService.captureAndRecognize(source);
      if (!mounted) return;

      if (result == null) {
        // Kullanıcı kamera veya galeri seçimini iptal etti.
        return;
      }

      if (!result.hasReadableText) {
        setState(() {
          _lastOcrResult = result;
          _showingFullRawOcr = false;
          _ocrErrorMessage =
              'Fotoğrafta okunabilir metin bulunamadı. Daha aydınlık ve net '
              'bir fotoğraf çekebilir, başka bir görsel seçebilir veya metni '
              'aşağıya elle yazabilirsiniz.';
        });
        return;
      }

      setState(() {
        _lastOcrResult = result;
        _usedOcr = true;
        _showingFullRawOcr = false;
        _ingredientsController.text = result.cleaned.suggestedText;
        final suggestedName = result.cleaned.suggestedProductName;
        if (suggestedName != null &&
            (_nameController.text.trim().isEmpty || _nameAutoFilledFromOcr)) {
          _nameController.text = suggestedName;
          _nameAutoFilledFromOcr = true;
        }
        // Güvenlik kuralı: OCR metni her dolduğunda kullanıcı onayı sıfırlanır.
        _confirmedByUser = false;
        _ocrErrorMessage = null;
      });
    } on OcrException catch (e) {
      if (!mounted) return;
      setState(() => _ocrErrorMessage = e.message);
    } catch (_) {
      if (!mounted) return;
      setState(() {
        _ocrErrorMessage =
            'Etiket metni okunurken beklenmeyen bir hata oluştu. Lütfen '
            'tekrar deneyin veya metni elle girin.';
      });
    } finally {
      if (mounted) {
        setState(() => _isReadingOcr = false);
      }
    }
  }

  void _toggleRawOcrText() {
    final ocr = _lastOcrResult;
    if (ocr == null) return;
    setState(() {
      _showingFullRawOcr = !_showingFullRawOcr;
      _ingredientsController.text = _showingFullRawOcr
          ? ocr.cleaned.rawCleanedText
          : ocr.cleaned.suggestedText;
      _confirmedByUser = false;
    });
  }

  void _clearOcrPreview() {
    setState(() {
      _lastOcrResult = null;
      _showingFullRawOcr = false;
      _ocrErrorMessage = null;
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

  Future<void> _submitAnalysis() async {
    final text = _ingredientsController.text.trim();
    if (text.isEmpty || !_confirmedByUser) return;

    setState(() {
      _isAnalyzing = true;
      _errorMessage = null;
    });

    try {
      final restrictions = context.read<ProfileViewModel>().restrictions;
      final repo = context.read<AnalysisRepository>();
      final result = await repo.analyzeText(
        inputType: (_usedOcr || widget.startInPhotoMode)
            ? AnalysisInputType.labelPhoto
            : AnalysisInputType.manual,
        ingredientsText: text,
        textConfirmedByUser: _confirmedByUser,
        restrictions: restrictions,
        productName: _nameController.text.trim(),
        barcode: widget.initialBarcode,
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
    final ocrService = context.read<OcrService>();
    final hasText = _ingredientsController.text.trim().isNotEmpty;
    final restrictionCount = context
        .watch<ProfileViewModel>()
        .restrictions
        .length;
    final busy = _isAnalyzing || _isReadingOcr;

    return Scaffold(
      appBar: AppBar(
        title: Text(
          widget.startInPhotoMode
              ? 'Etiket Fotoğrafı (OCR)'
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

          // Cihaz içi OCR kartı (Fotoğraf modunda belirgin, manuel modda
          // isteğe bağlı hızlı erişim olarak yer alır)
          _buildOcrCard(theme, ocrSupported: ocrService.isSupported, busy: busy),
          const SizedBox(height: 12),

          // Fotoğraf önizleme + OCR durum bilgisi
          if (_lastOcrResult != null) ...[
            _buildOcrResultCard(theme, _lastOcrResult!),
            const SizedBox(height: 12),
          ],

          if (_ocrErrorMessage != null) ...[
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
                        _ocrErrorMessage!,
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
            onChanged: (_) => setState(() => _nameAutoFilledFromOcr = false),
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
                          _nameAutoFilledFromOcr = false;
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
          const SizedBox(height: 12),
          CheckboxListTile(
            contentPadding: EdgeInsets.zero,
            value: _confirmedByUser,
            onChanged: busy
                ? null
                : (value) {
                    setState(() => _confirmedByUser = value ?? false);
                  },
            title: const Text('Etiket metnini kontrol ettim ve onaylıyorum'),
            subtitle: const Text(
              'OCR hatalarının veya eksik metnin yanlış değerlendirmeye yol '
              'açmaması için metni onaylamanız gerekir.',
            ),
          ),

          if (_errorMessage != null) ...[
            const SizedBox(height: 8),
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

          const SizedBox(height: 12),
          FilledButton.icon(
            onPressed: hasText && _confirmedByUser && !busy
                ? _submitAnalysis
                : null,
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
                  : 'İçerikleri Analiz Et ($restrictionCount kısıtlama)',
            ),
          ),
          const SizedBox(height: 16),
          const DisclaimerCard(),
        ],
      ),
    );
  }

  Widget _buildOcrCard(
    ThemeData theme, {
    required bool ocrSupported,
    required bool busy,
  }) {
    return Card(
      child: Padding(
        padding: const EdgeInsets.all(14),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Row(
              children: [
                Icon(
                  Icons.document_scanner_outlined,
                  color: theme.colorScheme.primary,
                ),
                const SizedBox(width: 8),
                Expanded(
                  child: Text(
                    widget.startInPhotoMode
                        ? 'Etiket Fotoğrafından Metin Oku (Cihaz İçi OCR)'
                        : 'İstersen Fotoğraftan OCR ile Oku',
                    style: theme.textTheme.titleSmall?.copyWith(
                      fontWeight: FontWeight.w700,
                    ),
                  ),
                ),
              ],
            ),
            const SizedBox(height: 6),
            Text(
              'Fotoğraf sunucuya gönderilmez; Google ML Kit ile yalnızca bu '
              'cihazda metne çevrilir. Okunan metni aşağıda düzenleyip '
              'onaylayabilirsin.',
              style: theme.textTheme.bodySmall?.copyWith(
                color: theme.colorScheme.onSurfaceVariant,
              ),
            ),
            if (!ocrSupported) ...[
              const SizedBox(height: 10),
              Container(
                padding: const EdgeInsets.all(10),
                decoration: BoxDecoration(
                  color: theme.colorScheme.surfaceContainerHighest,
                  borderRadius: BorderRadius.circular(10),
                ),
                child: Row(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Icon(
                      Icons.info_outline,
                      size: 18,
                      color: theme.colorScheme.onSurfaceVariant,
                    ),
                    const SizedBox(width: 8),
                    Expanded(
                      child: Text(
                        'Cihaz içi ML Kit OCR yalnızca Android/iOS cihazlarda '
                        'çalışır. Web/masaüstünde içerik metnini aşağıya '
                        'yazabilir veya örnek etiketleri kullanabilirsiniz.',
                        style: theme.textTheme.bodySmall,
                      ),
                    ),
                  ],
                ),
              ),
            ],
            const SizedBox(height: 12),
            if (_isReadingOcr)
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
                      'Etiket metni cihazda okunuyor (fotoğraf sunucuya gönderilmez)...',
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
                      onPressed: ocrSupported && !busy
                          ? () => _runOcr(OcrSource.camera)
                          : null,
                      icon: const Icon(Icons.photo_camera_outlined, size: 18),
                      label: const Text('Kamerayla Çek'),
                    ),
                  ),
                  const SizedBox(width: 10),
                  Expanded(
                    child: FilledButton.tonalIcon(
                      onPressed: ocrSupported && !busy
                          ? () => _runOcr(OcrSource.gallery)
                          : null,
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

  Widget _buildOcrResultCard(ThemeData theme, OcrCaptureResult result) {
    final cleaned = result.cleaned;
    final hasAlternativeRaw =
        cleaned.foundIngredientsHeader &&
        cleaned.rawCleanedText != cleaned.suggestedText;

    return Card(
      child: Padding(
        padding: const EdgeInsets.all(12),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Row(
              children: [
                Icon(
                  cleaned.isEmpty
                      ? Icons.image_not_supported_outlined
                      : Icons.check_circle_outline,
                  size: 18,
                  color: cleaned.isEmpty
                      ? theme.colorScheme.error
                      : theme.colorScheme.primary,
                ),
                const SizedBox(width: 8),
                Expanded(
                  child: Text(
                    cleaned.isEmpty
                        ? 'Seçilen Fotoğraf (Metin Okunamadı)'
                        : cleaned.foundIngredientsHeader
                        ? 'İçindekiler bölümü otomatik ayrıştırıldı'
                        : 'Fotoğraftaki metin okundu',
                    style: theme.textTheme.labelLarge?.copyWith(
                      fontWeight: FontWeight.w700,
                    ),
                  ),
                ),
                IconButton(
                  tooltip: 'Önizlemeyi kapat',
                  visualDensity: VisualDensity.compact,
                  onPressed: _clearOcrPreview,
                  icon: const Icon(Icons.close, size: 18),
                ),
              ],
            ),
            if (result.previewBytes != null) ...[
              const SizedBox(height: 8),
              GestureDetector(
                onTap: () => _showZoomablePreview(result.previewBytes!),
                child: Stack(
                  children: [
                    ClipRRect(
                      borderRadius: BorderRadius.circular(10),
                      child: SizedBox(
                        width: double.infinity,
                        height: 150,
                        child: Image.memory(
                          result.previewBytes!,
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
                            Icon(
                              Icons.zoom_in,
                              size: 16,
                              color: Colors.white,
                            ),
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
            if (!cleaned.isEmpty) ...[
              const SizedBox(height: 8),
              Text(
                'Aşağıdaki metni etiketle karşılaştırıp varsa harf/rakam '
                'hatalarını düzelttikten sonra onay kutusunu işaretleyin.',
                style: theme.textTheme.bodySmall?.copyWith(
                  color: theme.colorScheme.onSurfaceVariant,
                ),
              ),
            ],
            if (cleaned.suspiciousHints.isNotEmpty) ...[
              const SizedBox(height: 8),
              for (final hint in cleaned.suspiciousHints)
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
                          hint,
                          style: theme.textTheme.bodySmall?.copyWith(
                            color: const Color(0xFF92400E),
                          ),
                        ),
                      ),
                    ],
                  ),
                ),
            ],
            if (hasAlternativeRaw) ...[
              const SizedBox(height: 6),
              Align(
                alignment: Alignment.centerRight,
                child: TextButton.icon(
                  onPressed: _toggleRawOcrText,
                  icon: Icon(
                    _showingFullRawOcr
                        ? Icons.filter_alt_outlined
                        : Icons.notes_outlined,
                    size: 16,
                  ),
                  label: Text(
                    _showingFullRawOcr
                        ? 'Sadece İçindekiler Bölümünü Kullan'
                        : 'Tüm Okunan Ham Metni Yükle',
                  ),
                ),
              ),
            ],
          ],
        ),
      ),
    );
  }
}
