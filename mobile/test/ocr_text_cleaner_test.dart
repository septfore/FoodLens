import 'package:flutter_test/flutter_test.dart';
import 'package:foodwise/services/ocr_text_cleaner.dart';

void main() {
  group('OcrTextCleaner birim testleri', () {
    test('Satır sonu tireli bölünmeleri birleştirir ve E-kodunu korur', () {
      const raw = '''
İçindekiler: Buğ-
day unu, şeker, emülgat-
ör (soya lesitini, E-322), kakao.
''';
      final cleaned = OcrTextCleaner.clean(raw);

      expect(cleaned.foundIngredientsHeader, isTrue);
      expect(cleaned.suggestedText, contains('Buğday unu'));
      expect(cleaned.suggestedText, contains('emülgatör'));
      expect(cleaned.suggestedText, contains('E-322'));
    });

    test(
      'Paket arkasından İçindekiler bölümünü ayırır ve besin tablosundan sonraki alerjen uyarısını korur',
      () {
        const raw = '''
ÇITIR KAKAOLU BİSKÜVİ
Günün her saatinde keyifle!
İÇİNDEKİLER: Buğday unu, bitkisel yağ (palm), şeker, kakao (%5).
Besin Değerleri (100g)
Enerji: 480 kcal
Yağ: 21 g
Saklama Koşulları: Serin ve kuru yerde saklayınız.
Alerjen Uyarısı:
Eser miktarda fındık, süt ve susam içerebilir.
''';
        final cleaned = OcrTextCleaner.clean(raw);

        expect(cleaned.foundIngredientsHeader, isTrue);
        expect(cleaned.suggestedProductName, 'Çıtır Kakaolu Bisküvi');
        expect(cleaned.suggestedText, startsWith('İÇİNDEKİLER:'));
        expect(cleaned.suggestedText, isNot(contains('Günün her saatinde')));
        expect(cleaned.suggestedText, isNot(contains('Enerji: 480 kcal')));
        expect(cleaned.suggestedText, contains('Alerjen Uyarısı:'));
        expect(
          cleaned.suggestedText,
          contains('Eser miktarda fındık, süt ve susam içerebilir.'),
        );
        expect(cleaned.rawCleanedText, contains('Enerji: 480 kcal'));
      },
    );

    test('İngilizce Ingredients başlığını ve May contain uyarısını ayırır', () {
      const raw = '''
BRAND NAME
Ingredients: Rice flour, sugar, cocoa butter, sea salt.
Nutrition Facts
Calories 410
May contain traces of peanuts.
''';
      final cleaned = OcrTextCleaner.clean(raw);

      expect(cleaned.foundIngredientsHeader, isTrue);
      expect(cleaned.suggestedText, startsWith('Ingredients:'));
      expect(cleaned.suggestedText, isNot(contains('Calories 410')));
      expect(cleaned.suggestedText, contains('May contain traces of peanuts.'));
    });

    test('Başlık yoksa temizlenmiş tam metne geri döner', () {
      const raw = 'Pirinç unu, hurma ezmesi,\ndeniz tuzu, tarçın.';
      final cleaned = OcrTextCleaner.clean(raw);

      expect(cleaned.foundIngredientsHeader, isFalse);
      expect(cleaned.suggestedText, 'Pirinç unu, hurma ezmesi, deniz tuzu, tarçın.');
      expect(cleaned.suspiciousHints, isEmpty);
    });

    test('Gürültülü veya çok kısa OCR metninde kalite uyarısı üretir', () {
      final shortResult = OcrTextCleaner.clean('Şeker');
      expect(shortResult.suspiciousHints, isNotEmpty);

      final noisyResult = OcrTextCleaner.clean(
        'İçindekiler: Buğday unu, |||| ??? şeker, ^^^ kakao',
      );
      expect(noisyResult.suspiciousHints, isNotEmpty);
    });

    test('Boş veya yalnızca boşluk içeren OCR çıktısını temizce işler', () {
      final cleaned = OcrTextCleaner.clean('   \n\t  ');
      expect(cleaned.isEmpty, isTrue);
      expect(cleaned.suggestedText, isEmpty);
      expect(cleaned.foundIngredientsHeader, isFalse);
    });

    test('OCR kaynaklı bozuk yüzde işaretlerini (%65 vb.) düzeltir', () {
      const raw =
          'İçindekiler: Buğday unu (Yo65), kakao (o/o4), fındık (12 °/o), tuz.';
      final cleaned = OcrTextCleaner.clean(raw);

      expect(cleaned.suggestedText, contains('(%65)'));
      expect(cleaned.suggestedText, contains('(%4)'));
      expect(cleaned.suggestedText, contains('(12%)'));
    });
  });
}
