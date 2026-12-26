import 'package:flutter_test/flutter_test.dart';

import 'package:foodwise/models/enums.dart';
import 'package:foodwise/models/ocr_extract_result.dart';

void main() {
  group('Faz 2 Gemini Vision OCR model testleri', () {
    test('VisionOcrResult.fromJson ve toCompareItemInput tüm alanları doğru taşır', () {
      final parsed = VisionOcrResult.fromJson({
        'engine': 'gemini_vision',
        'model': 'gemini-3.5-flash-lite',
        'cached': false,
        'product_name': 'Kakaolu Bisküvi',
        'brand': 'Test Marka',
        'barcode': '8695077002563',
        'ingredients_text': 'Buğday unu (%65), şeker, kakao (%4).',
        'trace_statements': ['Eser miktarda fındık içerebilir.'],
        'nutrition_per_100': {
          'basis': 'per_100g',
          'energy_kcal': 486,
          'fat_g': 21.0,
          'saturated_fat_g': 9.8,
          'carbohydrates_g': 67.0,
          'sugars_g': 31.0,
          'fiber_g': 2.8,
          'protein_g': 5.8,
          'salt_g': 0.65,
        },
        'quantity': {
          'value': 130,
          'unit': 'g',
          'raw': '130 g',
        },
        'macro_consistent': true,
        'confidence_notes_tr': <String>[],
      });

      expect(parsed.hasBarcode, isTrue);
      expect(parsed.barcode, '8695077002563');
      expect(parsed.hasIngredients, isTrue);
      expect(parsed.hasNutrition, isTrue);
      expect(parsed.nutritionPer100?.basis, NutritionBasis.per100g);
      expect(parsed.nutritionPer100?.energyKcal, 486.0);
      expect(parsed.quantity?.displayText, '130 g');

      final compareInput = parsed.toCompareItemInput();
      final apiJson = compareInput.toApiJson();
      expect(apiJson.containsKey('barcode'), isFalse);
      expect(apiJson['name'], 'Kakaolu Bisküvi');
      expect(apiJson['brand'], 'Test Marka');
      expect(apiJson['ingredients_text'], 'Buğday unu (%65), şeker, kakao (%4).');
      expect(apiJson['quantity_value'], 130.0);
      expect(apiJson['quantity_unit'], 'g');
      expect((apiJson['nutrition'] as Map<String, dynamic>)['energy_kcal'], 486.0);
    });
  });
}
