import '../core/api_client.dart';
import '../models/alternative.dart';
import '../models/analysis_result.dart';
import '../models/compare_result.dart';
import '../models/enums.dart';
import '../models/product.dart';
import '../models/user_restriction.dart';

/// Barkod sorgulama, ortak ürün/besin katkısı, marka grupları ve alternatif
/// karşılaştırma uç noktalarını yöneten repository.
class ProductRepository {
  const ProductRepository(this._apiClient);

  final ApiClient _apiClient;

  Future<Product> fetchByBarcode(String barcode) async {
    final cleaned = barcode.replaceAll(RegExp(r'[\s\-]'), '');
    final json = await _apiClient.getJson('/v1/products/$cleaned');
    return Product.fromJson(json);
  }

  /// Marka bazlı karşılaştırma gruplarını (`GET /v1/product-groups`) getirir.
  Future<List<ProductGroupOption>> fetchProductGroups() async {
    final json = await _apiClient.getJson('/v1/product-groups');
    final raw = json['groups'];
    if (raw is! List) return ProductGroupOption.standard;
    final parsed = raw
        .whereType<Map<String, dynamic>>()
        .map(ProductGroupOption.fromJson)
        .where((g) => g.key.isNotEmpty)
        .toList();
    return parsed.isEmpty ? ProductGroupOption.standard : parsed;
  }

  /// Eksik ürün ve besin değerlerini ortak kataloğa (`POST /v1/products`) kaydeder.
  Future<ProductContributionResult> contributeProduct({
    required String barcode,
    required String name,
    String? brand,
    required String categoryTag,
    String? productGroupKey,
    String? productGroupNameTr,
    double? quantityValue,
    required String quantityUnit,
    required String ingredientsText,
    double? energyKcal,
    double? fatG,
    double? saturatedFatG,
    double? carbohydratesG,
    double? sugarsG,
    double? fiberG,
    double? proteinG,
    double? saltG,
  }) async {
    final cleaned = barcode.replaceAll(RegExp(r'[\s\-]'), '');
    final trimmedBrand = brand?.trim();
    final trimmedGroup = productGroupKey?.trim();
    final trimmedGroupName = productGroupNameTr?.trim();
    final json = await _apiClient.postJson(
      '/v1/products',
      body: {
        'barcode': cleaned,
        'name': name.trim(),
        if (trimmedBrand != null && trimmedBrand.isNotEmpty)
          'brand': trimmedBrand,
        'category_tag': categoryTag,
        if (trimmedGroup != null && trimmedGroup.isNotEmpty)
          'product_group_key': trimmedGroup,
        if (trimmedGroupName != null && trimmedGroupName.isNotEmpty)
          'product_group_name_tr': trimmedGroupName,
        'quantity_value': ?quantityValue,
        'quantity_unit': quantityUnit,
        'ingredients_text': ingredientsText.trim(),
        'ingredients_lang': 'tr',
        'energy_kcal': ?energyKcal,
        'fat_g': ?fatG,
        'saturated_fat_g': ?saturatedFatG,
        'carbohydrates_g': ?carbohydratesG,
        'sugars_g': ?sugarsG,
        'fiber_g': ?fiberG,
        'protein_g': ?proteinG,
        'salt_g': ?saltG,
      },
    );
    return ProductContributionResult.fromJson(json);
  }

  /// Barkodlu bir ürün için kullanıcının kısıtlamalarına göre filtrelenmiş
  /// marka grubu veya kategori alternatiflerini getirir.
  Future<AlternativesComparison> fetchAlternativesForBarcode({
    required String barcode,
    required List<UserRestriction> restrictions,
    String? categoryTag,
    String? productGroupKey,
    AlternativeSortBy sortBy = AlternativeSortBy.nutriscore,
    int limit = 8,
  }) async {
    final cleaned = barcode.replaceAll(RegExp(r'[\s\-]'), '');
    final json = await _apiClient.postJson(
      '/v1/products/$cleaned/alternatives?limit=$limit',
      body: {
        'restrictions': [for (final r in restrictions) r.toApiInputJson()],
        if (categoryTag != null && categoryTag.isNotEmpty)
          'category_tag': categoryTag,
        if (productGroupKey != null && productGroupKey.isNotEmpty)
          'product_group_key': productGroupKey,
        'sort_by': sortBy.apiValue,
      },
    );
    return AlternativesComparison.fromJson(json);
  }

  /// Barkodsuz etiket/manuel analizler için otomatik tespit edilen veya verilen
  /// kategori/ürün grubunda filtrelenmiş benzer ürünleri getirir (`POST /v1/alternatives`).
  Future<AlternativesComparison> fetchAlternativesByCategory({
    String? categoryTag,
    String? productGroupKey,
    String? targetName,
    required List<UserRestriction> restrictions,
    NutritionBasis? comparisonBasis,
    NutritionInfo? targetNutrition,
    String? targetIngredientsText,
    String? excludeBarcode,
    AlternativeSortBy sortBy = AlternativeSortBy.nutriscore,
    int limit = 8,
  }) async {
    final basisApi = switch (comparisonBasis) {
      NutritionBasis.per100g => 'per_100g',
      NutritionBasis.per100ml => 'per_100ml',
      _ => null,
    };
    final trimmedName = targetName?.trim();
    final json = await _apiClient.postJson(
      '/v1/alternatives?limit=$limit',
      body: {
        if (categoryTag != null && categoryTag.isNotEmpty)
          'category_tag': categoryTag,
        if (productGroupKey != null && productGroupKey.isNotEmpty)
          'product_group_key': productGroupKey,
        if (trimmedName != null && trimmedName.isNotEmpty)
          'target_name': trimmedName,
        'comparison_basis': ?basisApi,
        if (targetNutrition != null) 'target_nutrition': targetNutrition.toJson(),
        if (targetIngredientsText != null &&
            targetIngredientsText.trim().isNotEmpty)
          'target_ingredients_text': targetIngredientsText.trim(),
        if (excludeBarcode != null && excludeBarcode.isNotEmpty)
          'exclude_barcode': excludeBarcode,
        'sort_by': sortBy.apiValue,
        'restrictions': [for (final r in restrictions) r.toApiInputJson()],
      },
    );
    return AlternativesComparison.fromJson(json);
  }

  /// Herhangi iki ürünü (barkod, geçmiş veya OCR etiketi) yan yana karşılaştırır
  /// (`POST /v1/compare`).
  Future<DirectComparisonResult> compareProducts({
    required CompareItemInput productA,
    required CompareItemInput productB,
    required List<UserRestriction> restrictions,
  }) async {
    final json = await _apiClient.postJson(
      '/v1/compare',
      body: {
        'product_a': productA.toApiJson(),
        'product_b': productB.toApiJson(),
        'restrictions': [for (final r in restrictions) r.toApiInputJson()],
      },
    );
    return DirectComparisonResult.fromJson(json);
  }
}
