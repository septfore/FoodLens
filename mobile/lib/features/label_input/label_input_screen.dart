import 'package:flutter/material.dart';

import '../../core/widgets/disclaimer_card.dart';

/// Etiket fotoğrafı (OCR sonrası) ve manuel içerik girişi için ortak ekran.
///
/// Tasarım gereği OCR metni doğrudan analize gönderilmez; kullanıcı önce
/// bu ekranda metni görür, hatalı okunan yerleri düzeltir ve onaylar.
/// Aşama 5'te kural motoruna, Aşama 6'da ML Kit OCR'ye bağlanacak.
class LabelInputScreen extends StatefulWidget {
  const LabelInputScreen({
    super.key,
    this.startInPhotoMode = false,
  });

  final bool startInPhotoMode;

  @override
  State<LabelInputScreen> createState() => _LabelInputScreenState();
}

class _LabelInputScreenState extends State<LabelInputScreen> {
  final TextEditingController _nameController = TextEditingController();
  final TextEditingController _ingredientsController = TextEditingController();
  bool _confirmedByUser = false;

  @override
  void dispose() {
    _nameController.dispose();
    _ingredientsController.dispose();
    super.dispose();
  }

  void _fillSampleOcrText() {
    setState(() {
      _nameController.text = 'Örnek Yulaflı Bar';
      _ingredientsController.text =
          'Hurma ezmesi, yulaf ezmesi, badem (%12), kakao tozu, doğal aroma verici. '
          'Eser miktarda yer fıstığı ve süt içerebilir.';
      _confirmedByUser = false;
    });
  }

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final hasText = _ingredientsController.text.trim().isNotEmpty;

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
                      'Aşama 6\'da Google ML Kit ile fotoğraf cihazda metne '
                      'dönüştürülüp aşağıdaki kutuya doldurulacak. Fotoğraf '
                      'sunucuya gönderilmeyecek.',
                      style: theme.textTheme.bodySmall?.copyWith(
                        color: theme.colorScheme.onSurfaceVariant,
                      ),
                    ),
                    const SizedBox(height: 10),
                    OutlinedButton.icon(
                      onPressed: _fillSampleOcrText,
                      icon: const Icon(Icons.auto_fix_high_outlined),
                      label: const Text('Örnek OCR Metni Doldur'),
                    ),
                  ],
                ),
              ),
            ),
            const SizedBox(height: 16),
          ],

          TextField(
            controller: _nameController,
            decoration: const InputDecoration(
              labelText: 'Ürün adı (isteğe bağlı)',
            ),
          ),
          const SizedBox(height: 12),
          TextField(
            controller: _ingredientsController,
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
            onChanged: (value) {
              setState(() => _confirmedByUser = value ?? false);
            },
            title: const Text('Etiket metnini kontrol ettim ve onaylıyorum'),
            subtitle: const Text(
              'OCR hatalarının yanlış değerlendirmeye yol açmaması için '
              'metnin doğruluğunu onaylamanız gerekir.',
            ),
          ),
          const SizedBox(height: 12),
          FilledButton.icon(
            onPressed: hasText && _confirmedByUser
                ? () {
                    ScaffoldMessenger.of(context).showSnackBar(
                      const SnackBar(
                        content: Text(
                          'Gerçek metin analizi Aşama 5\'te kural motoru '
                          'eklendiğinde çalışacak.',
                        ),
                      ),
                    );
                  }
                : null,
            icon: const Icon(Icons.analytics_outlined),
            label: const Text('İçerikleri Analiz Et (Aşama 5)'),
          ),
          const SizedBox(height: 16),
          const DisclaimerCard(),
        ],
      ),
    );
  }
}
