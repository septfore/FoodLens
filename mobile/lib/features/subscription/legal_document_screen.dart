import 'package:flutter/material.dart';
import 'package:flutter/services.dart';

import '../../config/env.dart';

enum LegalDocumentType { privacyPolicy, termsOfUse }

class LegalDocumentArgs {
  const LegalDocumentArgs({required this.type, this.url});

  final LegalDocumentType type;
  final String? url;
}

/// Uygulama içi Gizlilik Politikası ve Kullanım Koşulları (EULA) görüntüleyici.
///
/// Apple Review gerekliliği olarak kullanıcı her zaman hem uygulama içinde hem
/// de GitHub Pages üzerindeki kalıcı HTTPS adresinden yasal metinlere ulaşabilir.
class LegalDocumentScreen extends StatelessWidget {
  const LegalDocumentScreen({super.key, required this.args});

  final LegalDocumentArgs args;

  @override
  Widget build(BuildContext context) {
    final isPrivacy = args.type == LegalDocumentType.privacyPolicy;
    final title = isPrivacy
        ? 'Gizlilik Politikası'
        : 'Kullanım Koşulları (EULA)';
    final url =
        args.url ??
        (isPrivacy ? AppEnv.privacyPolicyUrl : AppEnv.termsOfUseUrl);
    final theme = Theme.of(context);

    final sections = isPrivacy ? _privacySections : _termsSections;

    return Scaffold(
      appBar: AppBar(title: Text(title)),
      body: ListView(
        padding: const EdgeInsets.fromLTRB(16, 12, 16, 32),
        children: [
          Card(
            child: Padding(
              padding: const EdgeInsets.all(14),
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Text(
                    'Kalıcı Web Adresi (GitHub Pages)',
                    style: theme.textTheme.labelMedium?.copyWith(
                      color: theme.colorScheme.primary,
                      fontWeight: FontWeight.w700,
                    ),
                  ),
                  const SizedBox(height: 4),
                  SelectableText(
                    url,
                    style: theme.textTheme.bodySmall?.copyWith(
                      fontFamily: 'monospace',
                    ),
                  ),
                  const SizedBox(height: 8),
                  OutlinedButton.icon(
                    onPressed: () async {
                      await Clipboard.setData(ClipboardData(text: url));
                      if (!context.mounted) return;
                      ScaffoldMessenger.of(context).showSnackBar(
                        const SnackBar(content: Text('Bağlantı kopyalandı.')),
                      );
                    },
                    icon: const Icon(Icons.copy_outlined, size: 16),
                    label: const Text('Bağlantıyı Kopyala'),
                  ),
                ],
              ),
            ),
          ),
          const SizedBox(height: 12),
          for (final section in sections) ...[
            Card(
              child: Padding(
                padding: const EdgeInsets.all(14),
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text(
                      section.$1,
                      style: theme.textTheme.titleSmall?.copyWith(
                        fontWeight: FontWeight.w700,
                      ),
                    ),
                    const SizedBox(height: 6),
                    Text(
                      section.$2,
                      style: theme.textTheme.bodyMedium?.copyWith(height: 1.45),
                    ),
                  ],
                ),
              ),
            ),
            const SizedBox(height: 10),
          ],
        ],
      ),
    );
  }

  static const List<(String, String)> _privacySections = [
    (
      '1. Kişisel Sağlık Verileri Yalnızca Cihazınızda Kalır',
      'FoodWise gizlilik öncelikli hibrit mimari kullanır. Alerjileriniz, '
          'çölyak/intolerans seçimleriniz, beslenme tercihleriniz, profil adınız, '
          'profil fotoğrafınız ve analiz geçmişiniz yalnızca kendi cihazınızda '
          'saklanır; hiçbir zaman sunucu veritabanında depolanmaz.',
    ),
    (
      '2. Sunucuda Tutulan Asgari Veriler',
      'Apple ile Giriş yaptığınızda veya abonelik başlattığınızda sunucumuzda '
          'yalnızca anonim hesap kimliği (Supabase user_id), abonelik planı '
          '(free veya pro) ve haftalık akıllı işlem sayacı tutulur. Kişisel '
          'kısıtlamalarınız bu tablolara yazılmaz.',
    ),
    (
      '3. Etiket Fotoğrafları ve Yapay Zekâ İşleme',
      'Akıllı Vision OCR kullanıldığında yalnızca kırptığınız ürün ambalajı '
          'fotoğrafı metin/besin okuma amacıyla bellekte işlenir; diske '
          'kaydedilmez ve alerji/hastalık profilinizle eşleştirilmez.',
    ),
    (
      '4. Kalıcı Hesap Silme Hakkı',
      'Beslenme Profilim ekranındaki "Hesabımı Kalıcı Sil" düğmesiyle '
          'oturum hesabınızı, sunucudaki abonelik/kota kayıtlarınızı ve '
          'cihazdaki tüm yerel verilerinizi tek adımda kalıcı olarak '
          'silebilirsiniz.',
    ),
  ];

  static const List<(String, String)> _termsSections = [
    (
      '1. Bilgilendirme Amaçlı Kullanım ve Tıbbi Feragatname',
      'FoodWise yalnızca ambalaj etiketindeki içerik ve besin bilgilerini '
          'kolayca okumanıza yardımcı olur; tıbbi tavsiye, tanı veya kesin '
          'güvenlik garantisi sunmaz. Ürün formülleri üretici tarafından '
          'değiştirilebilir; tüketmeden önce mutlaka fiziksel ambalaj üzerindeki '
          'güncel içindekiler ve alerjen uyarılarını kontrol edin.',
    ),
    (
      '2. Ücretsiz ve Pro Kullanım Koşulları',
      'Barkod tarama, manuel içerik analizi ve cihaz içi temel okuma her zaman '
          'ücretsizdir. Akıllı Vision OCR ve 2 ürün yan yana karşılaştırma '
          'özellikleri ücretsiz planda haftalık 3 işlemle sınırlıdır (her '
          'Pazartesi 00:00 UTC\'de yenilenir). FoodWise Pro bu sınırları kaldırır.',
    ),
    (
      '3. Otomatik Yenilenen Abonelikler ve İptal (Apple App Store)',
      'Ödeme, satın alma onayıyla Apple kimliği hesabınızdan tahsil edilir. '
          'Abonelik, mevcut dönemin bitiminden en az 24 saat önce otomatik '
          'yenileme kapatılmadığı sürece aynı süre ve fiyatla otomatik yenilenir. '
          'Aboneliğinizi dilediğiniz zaman iPhone Ayarlar → Apple Kimliği → '
          'Abonelikler bölümünden yönetebilir veya iptal edebilirsiniz.',
    ),
    (
      '4. Veri Kaynakları ve İade Politikası',
      'Ürün verileri Open Food Facts (ODbL) ve doğrulanmış etiket kayıtlarına '
          'dayanır. App Store üzerinden yapılan satın alımlarda iade talepleri '
          'Apple\'ın standart iade politikası üzerinden yürütülür.',
    ),
  ];
}
