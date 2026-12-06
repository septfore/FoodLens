import 'package:flutter_test/flutter_test.dart';

import 'package:foodwise/models/enums.dart';
import 'package:foodwise/models/product.dart';

void main() {
  group('Product JSON ayrıştırma testleri', () {
    test('Bilinen sıvı ürünü ve 100 ml / alerjen / kalite alanlarını okur', () {
      final product = Product.fromJson({
        'barcode': '5449000000996',
        'name': 'Kola',
        'brand': 'Örnek İçecek',
        'category_tag': 'en:colas',
        'quantity': {'value': 330, 'unit': 'ml', 'raw': '330 ml'},
        'ingredients_text': 'Su, şeker, karbondioksit.',
        'ingredients_lang': 'tr',
        'declared_allergens': [
          {
            'code': 'gluten',
            'label_tr': 'Glüten',
            'type': 'contains',
            'source': 'off_tags',
          },
          {
            'code': 'nuts',
            'label_tr': 'Sert Kabuklu Yemişler',
            'type': 'traces',
            'source': 'off_tags',
          },
        ],
        'nutrition': [
          {
            'basis': 'per_100ml',
            'energy_kcal': 42,
            'sugars_g': 10.6,
          },
        ],
        'scores': {
          'nutriscore_grade': 'E',
          'nova_group': 4,
          'source': 'open_food_facts',
        },
        'data_quality': {
          'ingredients': 'sufficient',
          'nutrition': 'partial',
          'issues': ['Bazı besin değerleri eksik.'],
        },
        'source': {
          'type': 'open_food_facts',
          'label_tr': 'Open Food Facts',
          'verification': 'unverified',
          'last_modified': '2026-03-14T10:20:00Z',
          'attribution': 'Veriler Open Food Facts katkıcılarına aittir (ODbL).',
        },
        'cached': true,
      });

      expect(product.hasIngredients, isTrue);
      expect(product.cached, isTrue);
      expect(product.quantity?.displayText, '330 ml');
      expect(product.nutrition.single.basis, NutritionBasis.per100ml);
      expect(product.containsAllergens.length, 1);
      expect(product.traceAllergens.length, 1);
      expect(product.dataQuality.ingredients, DataQualityLevel.sufficient);
      expect(product.dataQuality.nutrition, DataQualityLevel.partial);
      expect(product.source.isVerified, isFalse);
      expect(product.source.lastUpdatedTr, '14.03.2026');
    });

    test('İçeriksiz üründe hasIngredients false ve kalite insufficient olur', () {
      final product = Product.fromJson({
        'barcode': '8690000000009',
        'name': 'İçeriksiz Ürün',
        'ingredients_text': null,
        'declared_allergens': <dynamic>[],
        'nutrition': <dynamic>[],
        'data_quality': {
          'ingredients': 'insufficient',
          'nutrition': 'insufficient',
          'issues': ['İçerik listesi bulunmuyor.'],
        },
        'source': {
          'type': 'open_food_facts',
          'label_tr': 'Open Food Facts',
          'verification': 'unverified',
        },
      });

      expect(product.hasIngredients, isFalse);
      expect(product.dataQuality.ingredients, DataQualityLevel.insufficient);
    });
  });
}
