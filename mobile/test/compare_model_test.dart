import 'package:flutter_test/flutter_test.dart';

import 'package:foodwise/models/analysis_result.dart';
import 'package:foodwise/models/compare_result.dart';
import 'package:foodwise/models/enums.dart';

void main() {
  group('Serbest 2 ürün karşılaştırma (POST /v1/compare) model testleri', () {
    test(
      'DirectComparisonResult.fromJson uyumlu birim, 1 paket ve simetrik farkları ayrıştırır',
      () {
        final parsed = DirectComparisonResult.fromJson({
          'product_a': {
            'barcode': '86903103',
            'name': 'Pınar Süt 200 ml',
            'brand': 'Pınar',
            'quantity_value': 200,
            'quantity_unit': 'ml',
            'overall_status': 'NO_CONFLICT_FOUND',
            'status_label_tr': 'Bilinen Çelişki Bulunmadı',
            'findings': <dynamic>[],
            'unknown_ingredients': <String>[],
            'has_cross_contamination_info': false,
            'data_quality': {
              'ingredients': 'sufficient',
              'nutrition': 'sufficient',
              'issues': <String>[],
            },
            'source': {
              'type': 'curated',
              'label_tr': 'FoodWise Doğrulanmış Katalog',
              'verification': 'curated',
            },
            'comparison_basis': 'per_100ml',
            'nutrition': {
              'basis': 'per_100ml',
              'energy_kcal': 60,
              'fat_g': 3.3,
              'protein_g': 3.0,
            },
            'pack_label_tr': '1 paket (200 ml)',
            'pack_nutrition': {
              'basis': 'per_serving',
              'serving_label': '1 paket (200 ml)',
              'energy_kcal': 120,
              'fat_g': 6.6,
              'protein_g': 6.0,
            },
            'additive_count': 0,
            'ingredients_count': 1,
          },
          'product_b': {
            'barcode': '8690504096009',
            'name': 'İçim Süt 200 ml',
            'brand': 'İçim',
            'quantity_value': 200,
            'quantity_unit': 'ml',
            'overall_status': 'NO_CONFLICT_FOUND',
            'status_label_tr': 'Bilinen Çelişki Bulunmadı',
            'findings': <dynamic>[],
            'unknown_ingredients': <String>[],
            'has_cross_contamination_info': false,
            'data_quality': {
              'ingredients': 'sufficient',
              'nutrition': 'sufficient',
              'issues': <String>[],
            },
            'source': {
              'type': 'curated',
              'label_tr': 'FoodWise Doğrulanmış Katalog',
              'verification': 'curated',
            },
            'comparison_basis': 'per_100ml',
            'nutrition': {
              'basis': 'per_100ml',
              'energy_kcal': 57,
              'fat_g': 3.0,
              'protein_g': 2.9,
            },
            'pack_label_tr': '1 paket (200 ml)',
            'pack_nutrition': {
              'basis': 'per_serving',
              'serving_label': '1 paket (200 ml)',
              'energy_kcal': 114,
              'fat_g': 6.0,
              'protein_g': 5.8,
            },
            'additive_count': 0,
            'ingredients_count': 1,
          },
          'units_compatible': true,
          'comparison_basis': 'per_100ml',
          'unit_compatibility_note_tr':
              'Her iki ürün de 100 ml temelinde karşılaştırıldı.',
          'nutrition_diff_b_minus_a': {'energy_kcal': -3.0, 'fat_g': -0.3},
          'pack_nutrition_diff_b_minus_a': {'energy_kcal': -6.0, 'fat_g': -0.6},
          'ingredient_diff_b_vs_a': {
            'absent_in_candidate_tr': <String>[],
            'extra_in_candidate_tr': <String>[],
            'additive_count_target': 0,
            'additive_count_candidate': 0,
            'highlights_tr': ['Yağ 0.3 g daha az'],
          },
          'ingredient_diff_a_vs_b': {
            'absent_in_candidate_tr': <String>[],
            'extra_in_candidate_tr': <String>[],
            'additive_count_target': 0,
            'additive_count_candidate': 0,
            'highlights_tr': <String>[],
          },
          'disclaimer_tr':
              'Bu liste bir karşılaştırmadır; güvenlik garantisi değildir.',
        });

        expect(parsed.unitsCompatible, isTrue);
        expect(parsed.comparisonBasis, NutritionBasis.per100ml);
        expect(parsed.hasBothPackNutrition, isTrue);
        expect(parsed.nutritionDiffBMinusA?.fatG, -0.3);
        expect(parsed.packNutritionDiffBMinusA?.fatG, -0.6);
        expect(parsed.productA.shortLabel, 'Pınar');
        expect(parsed.productB.shortLabel, 'İçim');
      },
    );

    test('CompareItemInput.fromAnalysis barkodsuz OCR analizini doğru paketler', () {
      const analysis = AnalysisResult(
        id: 'ocr-1',
        productName: 'Etiket: Pirinç unu',
        inputType: AnalysisInputType.labelPhoto,
        overallStatus: AnalysisStatus.noConflictFound,
        findings: <RestrictionFinding>[],
        ingredients: [
          IngredientItem(rawText: 'Pirinç unu', recognized: true),
          IngredientItem(rawText: 'Hurma ezmesi', recognized: true),
        ],
        unknownIngredients: <String>[],
        ingredientQuality: DataQualityLevel.sufficient,
        nutritionQuality: DataQualityLevel.insufficient,
        qualityIssues: <String>[],
        source: ProductSource(
          labelTr: 'Etiket Fotoğrafı (Onaylı Metin)',
          isVerified: false,
        ),
        hasCrossContaminationInfo: false,
        createdAtTr: 'Bugün · 01:30',
        disclaimerTr: 'Uyarı',
      );

      final input = CompareItemInput.fromAnalysis(analysis);
      final json = input.toApiJson();
      expect(json['barcode'], isNull);
      expect(json['name'], 'Etiket: Pirinç unu');
      expect(json['ingredients_text'], 'Pirinç unu, Hurma ezmesi');
    });
  });
}
