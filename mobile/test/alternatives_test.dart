import 'package:flutter_test/flutter_test.dart';

import 'package:foodwise/models/alternative.dart';
import 'package:foodwise/models/enums.dart';

void main() {
  group('Aşama 9 alternatif karşılaştırma model testleri', () {
    test('AlternativesComparison.fromJson farkları ve elenen sayaçları doğru ayrıştırır', () {
      final parsed = AlternativesComparison.fromJson({
        'target_barcode': '8690000001000',
        'target_name': 'Kakaolu Bisküvi',
        'category_tag': 'en:biscuits',
        'category_label_tr': 'Bisküvi ve Gofret',
        'comparison_basis': 'per_100g',
        'ranking_criteria_tr': 'Önce Nutri-Score, ardından düşük şeker.',
        'alternatives': [
          {
            'barcode': '8690000001001',
            'name': 'Glütensiz Pirinçli Bisküvi',
            'brand': 'Doğa Tahıl',
            'category_tag': 'en:biscuits',
            'status_for_user': 'NO_CONFLICT_FOUND',
            'data_quality': {
              'ingredients': 'sufficient',
              'nutrition': 'sufficient',
              'issues': <String>[],
            },
            'nutrition': {
              'basis': 'per_100g',
              'energy_kcal': 420,
              'sugars_g': 16.0,
              'saturated_fat_g': 2.1,
              'salt_g': 0.4,
            },
            'nutrition_diff': {
              'energy_kcal': -60.0,
              'sugars_g': -14.0,
              'saturated_fat_g': -7.4,
              'salt_g': -0.2,
            },
            'scores': {
              'nutriscore_grade': 'B',
              'nova_group': 3,
              'source': 'curated',
            },
            'source': {
              'type': 'curated',
              'label_tr': 'FoodWise Doğrulanmış Katalog',
              'verification': 'curated',
              'attribution': 'Katalog verisi.',
            },
            'has_cross_contamination_info': false,
            'notes_tr': ['Etiket üzerinde çapraz bulaşma bilgisi bulunamadı.'],
          },
        ],
        'excluded_count': {
          'conflict': 2,
          'trace_warning': 1,
          'uncertain': 0,
          'insufficient_data': 3,
        },
        'message_tr': 'Bu liste bir karşılaştırmadır; güvenlik garantisi değildir.',
      });

      expect(parsed.categoryTag, 'en:biscuits');
      expect(parsed.comparisonBasis, NutritionBasis.per100g);
      expect(parsed.excludedCount.total, 6);
      expect(parsed.excludedCount.conflict, 2);
      expect(parsed.excludedCount.traceWarning, 1);
      expect(parsed.alternatives.length, 1);
      expect(parsed.alternatives.first.nutritionDiff?.sugarsG, -14.0);
      expect(parsed.alternatives.first.scores?.nutriScoreGrade, 'B');
      expect(parsed.alternatives.first.source.isVerified, isTrue);
    });
  });
}
