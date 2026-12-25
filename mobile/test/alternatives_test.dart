import 'package:flutter_test/flutter_test.dart';

import 'package:foodwise/models/alternative.dart';
import 'package:foodwise/models/enums.dart';

void main() {
  group('Alternatif ve marka bazlı karşılaştırma model testleri', () {
    test(
      'AlternativesComparison.fromJson marka grubu, içerik farkı ve 1 paket verisini ayrıştırır',
      () {
        final parsed = AlternativesComparison.fromJson({
          'comparison_mode': 'brand_group',
          'product_group': {
            'key': 'milk_cocoa_200ml',
            'name_tr': '200 ml Kakaolu Süt',
            'parent_category_tag': 'en:dairy',
            'expected_unit': 'ml',
            'target_pack_value': 200,
            'pack_tolerance_pct': 25,
          },
          'sort_by': 'additives',
          'target_barcode': '8690000020001',
          'target_name': 'Kakaolu Süt 200 ml',
          'target_brand': 'Marka A (Klasik)',
          'target_nutrition': {
            'basis': 'per_100ml',
            'energy_kcal': 78,
            'fat_g': 2.2,
            'sugars_g': 10.8,
            'protein_g': 3.0,
          },
          'target_pack_label_tr': '1 paket (200 ml)',
          'target_pack_nutrition': {
            'basis': 'per_serving',
            'serving_label': '1 paket (200 ml)',
            'energy_kcal': 156,
            'fat_g': 4.4,
            'sugars_g': 21.6,
            'protein_g': 6.0,
          },
          'target_additive_count': 1,
          'category_tag': 'en:dairy',
          'category_label_tr': 'Süt Ürünleri ve Bitkisel İçecekler',
          'comparison_basis': 'per_100ml',
          'ranking_criteria_tr':
              'Önce en az katkı maddesi (E-kod) sayısı, ardından Nutri-Score.',
          'alternatives': [
            {
              'barcode': '8690000020003',
              'name': 'Hurmalı Laktozsuz Kakaolu Süt 200 ml',
              'brand': 'Marka C (Hurmalı Katkısız)',
              'category_tag': 'en:dairy',
              'product_group_key': 'milk_cocoa_200ml',
              'quantity_value': 200,
              'quantity_unit': 'ml',
              'status_for_user': 'NO_CONFLICT_FOUND',
              'data_quality': {
                'ingredients': 'sufficient',
                'nutrition': 'sufficient',
                'issues': <String>[],
              },
              'nutrition': {
                'basis': 'per_100ml',
                'energy_kcal': 58,
                'fat_g': 1.2,
                'sugars_g': 6.8,
                'protein_g': 3.3,
              },
              'nutrition_diff': {
                'energy_kcal': -20.0,
                'fat_g': -1.0,
                'sugars_g': -4.0,
                'protein_g': 0.3,
              },
              'pack_label_tr': '1 paket (200 ml)',
              'pack_nutrition': {
                'basis': 'per_serving',
                'serving_label': '1 paket (200 ml)',
                'energy_kcal': 116,
                'fat_g': 2.4,
                'sugars_g': 13.6,
                'protein_g': 6.6,
              },
              'pack_nutrition_diff': {
                'energy_kcal': -40.0,
                'fat_g': -2.0,
                'sugars_g': -8.0,
                'protein_g': 0.6,
              },
              'additive_count': 0,
              'ingredient_diff': {
                'absent_in_candidate_tr': [
                  'İlave şeker yok',
                  'Karragenan (E407) yok',
                  'Katkı maddesi (E-kod) yok',
                ],
                'extra_in_candidate_tr': ['Hurma ezmesi'],
                'additive_count_target': 1,
                'additive_count_candidate': 0,
                'highlights_tr': [
                  'Yağ 1 g daha az',
                  'Şeker 4 g daha az',
                  'Karragenan (E407) yok',
                ],
              },
              'scores': {
                'nutriscore_grade': 'A',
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
            'conflict': 1,
            'trace_warning': 0,
            'uncertain': 0,
            'insufficient_data': 0,
          },
          'message_tr':
              'Bu liste bir karşılaştırmadır; güvenlik garantisi değildir.',
        });

        expect(parsed.isBrandGroupMode, isTrue);
        expect(parsed.productGroup?.key, 'milk_cocoa_200ml');
        expect(parsed.sortBy, AlternativeSortBy.additives);
        expect(parsed.comparisonBasis, NutritionBasis.per100ml);
        expect(parsed.hasPackNutrition, isTrue);
        expect(parsed.targetPackNutrition?.sugarsG, 21.6);
        expect(parsed.targetAdditiveCount, 1);
        expect(parsed.excludedCount.total, 1);

        final item = parsed.alternatives.first;
        expect(item.productGroupKey, 'milk_cocoa_200ml');
        expect(item.additiveCount, 0);
        expect(item.nutritionDiff?.fatG, -1.0);
        expect(item.packNutritionDiff?.fatG, -2.0);
        expect(
          item.ingredientDiff?.absentInCandidateTr,
          contains('Karragenan (E407) yok'),
        );
        expect(item.ingredientDiff?.extraInCandidateTr, ['Hurma ezmesi']);
        expect(item.scores?.nutriScoreGrade, 'A');
        expect(item.source.isVerified, isTrue);
      },
    );

    test('AlternativeSortBy API ve Türkçe etiket dönüşümleri tutarlıdır', () {
      for (final opt in AlternativeSortBy.values) {
        expect(AlternativeSortByX.fromApi(opt.apiValue), opt);
        expect(opt.labelTr, isNotEmpty);
      }
      expect(
        ProductGroupOption.findByKey('milk_plain_200ml')?.nameTr,
        '200 ml Sade Süt',
      );
    });

    test('ProductContributionResult.fromJson pending moderasyon durumunu ayrıştırır', () {
      final parsed = ProductContributionResult.fromJson({
        'product': {
          'barcode': '8699555000001',
          'name': 'Test Bar',
          'category_tag': 'en:biscuits',
          'ingredients_text': 'Hurma ezmesi, kakao tozu.',
          'declared_allergens': <dynamic>[],
          'nutrition': <dynamic>[],
          'data_quality': {
            'ingredients': 'sufficient',
            'nutrition': 'insufficient',
            'issues': <String>[],
          },
          'source': {
            'type': 'user_label',
            'label_tr': 'Kullanıcı Önerisi (İnceleme Bekliyor)',
            'verification': 'unverified',
          },
          'cached': false,
        },
        'saved_to_supabase': true,
        'submission_id': 'sub-123',
        'moderation_status': 'pending',
        'precheck': {
          'warnings_tr': ['Enerji tutarsız görünüyor.'],
        },
        'message_tr': 'İnceleme kuyruğuna alındı.',
      });

      expect(parsed.isPendingModeration, isTrue);
      expect(parsed.submissionId, 'sub-123');
      expect(parsed.precheckWarningsTr, ['Enerji tutarsız görünüyor.']);
    });
  });
}
