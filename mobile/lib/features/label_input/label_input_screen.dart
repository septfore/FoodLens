import 'package:flutter/material.dart';
import 'package:provider/provider.dart';

import '../../config/router.dart';
import '../../core/api_exception.dart';
import '../../core/widgets/disclaimer_card.dart';
import '../../models/enums.dart';
import '../../repositories/analysis_repository.dart';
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

/// Etiket fotoğrafı (OCR sonrası) ve manuel içerik girişi için ortak ekran.
///
/// Tasarım gereği OCR veya yapıştırılan metin kullanıcı tarafından kontrol
/// edilip onaylanmadan analize gönderilmez. Onay sonrasında `POST /v1/analyses`
/// üzerinden deterministik kural motoruyla değerlendirilir.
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
      _errorMessage = null;
    });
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
        inputType: widget.startInPhotoMode
            ? AnalysisInputType.labelPhoto
            : AnalysisInputType.manual,
        ingredientsText: text,
        textConfirmedByUser: _confirmedByUser,
        restrictions: restrictions,
        productName: _nameController.text.trim(),
        barcode: widget.initialBarcode,
      );
      if (!mounted) return;
      context.read<HistoryViewModel>().addAnalysis(result);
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

    return Scaffold(
      appBar: AppBar(
        title: Text(
          widget.startInPhotoMode
              ? 'Etiket Fotoğrafı ve Metin Onayı'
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

          if (widget.startInPhotoMode) ...[
            Card(
              child: Padding(
                padding: const EdgeInsets.all(14),
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text(
                      'Kamera / Galeri OCR (Aşama 6)',
                      style: theme.textTheme.titleSmall?.copyWith(
                        fontWeight: FontWeight.w700,
                      ),
                    ),
                    const SizedBox(height: 6),
                    Text(
                      'Aşama 6\'da Google ML Kit fotoğrafı cihazda metne '
                      'çevirip aşağıya dolduracak. Şimdilik aşağıdaki örnek '
                      'etiketlerle canlı analiz motorunu hemen deneyebilirsin.',
                      style: theme.textTheme.bodySmall?.copyWith(
                        color: theme.colorScheme.onSurfaceVariant,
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
                onPressed: _isAnalyzing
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
                onPressed: _isAnalyzing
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
            enabled: !_isAnalyzing,
            decoration: const InputDecoration(
              labelText: 'Ürün adı (isteğe bağlı)',
            ),
          ),
          const SizedBox(height: 12),
          TextField(
            controller: _ingredientsController,
            enabled: !_isAnalyzing,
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
            onChanged: _isAnalyzing
                ? null
                : (value) {
                    setState(() => _confirmedByUser = value ?? false);
                  },
            title: const Text('Etiket metnini kontrol ettim ve onaylıyorum'),
            subtitle: const Text(
              'Hatalı veya eksik metnin yanlış değerlendirmeye yol açmaması '
              'için metni onaylamanız gerekir.',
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
            onPressed: hasText && _confirmedByUser && !_isAnalyzing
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
}
