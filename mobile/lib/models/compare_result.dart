import 'alternative.dart';
import 'analysis_result.dart';
import 'enums.dart';
import 'product.dart';

/// `POST /v1/compare` uç noktasına gönderilen tek bir ürün girdisi
/// (barkod veya etiket/geçmiş analizinden alınan içerik metni).
class CompareItemInput {
  const CompareItemInput({
    this.barcode,
    this.name,
    this.brand,
    this.ingredientsText,
    this.nutrition,
    this.quantityValue,
    this.quantityUnit,
    this.sourceLabelTr,
  });

  final String? barcode;
  final String? name;
  final String? brand;
  final String? ingredientsText;
  final NutritionInfo? nutrition;
  final double? quantityValue;
  final String? quantityUnit;
  final String? sourceLabelTr;

  String get displayTitle {
    final trimmedName = name?.trim() ?? '';
    if (trimmedName.isNotEmpty) return trimmedName;
    final trimmedBarcode = barcode?.trim() ?? '';
    if (trimmedBarcode.isNotEmpty) return 'Barkod: $trimmedBarcode';
    return 'Seçili Ürün';
  }

  String? get displaySubtitle {
    final parts = <String>[
      if (brand != null && brand!.trim().isNotEmpty) brand!.trim(),
      if (barcode != null && barcode!.trim().isNotEmpty)
        'Barkod: ${barcode!.trim()}'
      else if (sourceLabelTr != null && sourceLabelTr!.trim().isNotEmpty)
        sourceLabelTr!.trim(),
    ];
    return parts.isEmpty ? null : parts.join(' · ');
  }

  factory CompareItemInput.fromBarcode(
    String barcode, {
    String? name,
    String? brand,
  }) {
    final cleaned = barcode.replaceAll(RegExp(r'[\s\-]'), '');
    return CompareItemInput(
      barcode: cleaned,
      name: name,
      brand: brand,
    );
  }

  factory CompareItemInput.fromProduct(Product product) {
    final primaryNut = product.nutrition
        .where(
          (n) =>
              n.basis == NutritionBasis.per100g ||
              n.basis == NutritionBasis.per100ml,
        )
        .firstOrNull;
    return CompareItemInput(
      barcode: product.barcode,
      name: product.name,
      brand: product.brand,
      ingredientsText: product.ingredientsText,
      nutrition: primaryNut,
      quantityValue: product.quantity?.value,
      quantityUnit: product.quantity?.unit,
      sourceLabelTr: product.source.labelTr,
    );
  }

  factory CompareItemInput.fromAnalysis(AnalysisResult analysis) {
    final joinedIngredients = analysis.ingredients
        .map((i) => i.rawText.trim())
        .where((s) => s.isNotEmpty)
        .join(', ');
    return CompareItemInput(
      barcode: analysis.barcode,
      name: analysis.productName,
      brand: analysis.brand,
      ingredientsText: joinedIngredients.isNotEmpty ? joinedIngredients : null,
      nutrition: analysis.nutrition,
      sourceLabelTr: analysis.source.labelTr,
    );
  }

  Map<String, dynamic> toApiJson() {
    final cleanBarcode = barcode?.replaceAll(RegExp(r'[\s\-]'), '');
    final trimmedName = name?.trim();
    final trimmedBrand = brand?.trim();
    final trimmedText = ingredientsText?.trim();
    final trimmedSource = sourceLabelTr?.trim();
    return {
      if (cleanBarcode != null && cleanBarcode.isNotEmpty)
        'barcode': cleanBarcode,
      if (trimmedName != null && trimmedName.isNotEmpty) 'name': trimmedName,
      if (trimmedBrand != null && trimmedBrand.isNotEmpty)
        'brand': trimmedBrand,
      if (trimmedText != null && trimmedText.isNotEmpty)
        'ingredients_text': trimmedText,
      if (nutrition != null) 'nutrition': nutrition!.toJson(),
      'quantity_value': ?quantityValue,
      'quantity_unit': ?quantityUnit,
      if (trimmedSource != null && trimmedSource.isNotEmpty)
        'source_label_tr': trimmedSource,
    };
  }
}

/// Yan yana karşılaştırmada tek bir ürünün değerlendirilmiş özeti.
class ComparedProductSummary {
  const ComparedProductSummary({
    this.barcode,
    required this.name,
    this.brand,
    this.categoryTag,
    this.productGroupKey,
    this.quantityValue,
    this.quantityUnit,
    required this.overallStatus,
    required this.statusLabelTr,
    required this.findings,
    required this.unknownIngredients,
    required this.hasCrossContaminationInfo,
    this.traceNoticeTr,
    required this.dataQuality,
    required this.source,
    this.scores,
    this.comparisonBasis,
    this.nutrition,
    this.packLabelTr,
    this.packNutrition,
    this.additiveCount = 0,
    this.ingredientsCount = 0,
  });

  final String? barcode;
  final String name;
  final String? brand;
  final String? categoryTag;
  final String? productGroupKey;
  final double? quantityValue;
  final String? quantityUnit;
  final AnalysisStatus overallStatus;
  final String statusLabelTr;
  final List<RestrictionFinding> findings;
  final List<String> unknownIngredients;
  final bool hasCrossContaminationInfo;
  final String? traceNoticeTr;
  final ProductDataQuality dataQuality;
  final ProductSource source;
  final ProductScores? scores;
  final NutritionBasis? comparisonBasis;
  final NutritionInfo? nutrition;
  final String? packLabelTr;
  final NutritionInfo? packNutrition;
  final int additiveCount;
  final int ingredientsCount;

  String get shortLabel =>
      (brand != null && brand!.trim().isNotEmpty) ? brand!.trim() : name;

  factory ComparedProductSummary.fromJson(Map<String, dynamic> json) {
    final rawFindings = json['findings'];
    final rawUnknown = json['unknown_ingredients'];
    final rawQuality = json['data_quality'];
    final rawSource = json['source'];
    final rawScores = json['scores'];
    final rawBasis = json['comparison_basis'] as String?;
    final rawNut = json['nutrition'];
    final rawPackNut = json['pack_nutrition'];

    return ComparedProductSummary(
      barcode: json['barcode'] as String?,
      name: json['name'] as String? ?? 'Ürün',
      brand: json['brand'] as String?,
      categoryTag: json['category_tag'] as String?,
      productGroupKey: json['product_group_key'] as String?,
      quantityValue: (json['quantity_value'] as num?)?.toDouble(),
      quantityUnit: json['quantity_unit'] as String?,
      overallStatus: _parseStatus(json['overall_status'] as String?),
      statusLabelTr: json['status_label_tr'] as String? ?? '',
      findings: rawFindings is List
          ? rawFindings
              .whereType<Map<String, dynamic>>()
              .map(RestrictionFinding.fromJson)
              .toList()
          : const <RestrictionFinding>[],
      unknownIngredients: rawUnknown is List
          ? rawUnknown.whereType<String>().toList()
          : const <String>[],
      hasCrossContaminationInfo:
          json['has_cross_contamination_info'] as bool? ?? false,
      traceNoticeTr: json['trace_notice_tr'] as String?,
      dataQuality: rawQuality is Map<String, dynamic>
          ? ProductDataQuality.fromJson(rawQuality)
          : const ProductDataQuality(
              ingredients: DataQualityLevel.insufficient,
              nutrition: DataQualityLevel.insufficient,
              issues: <String>[],
            ),
      source: rawSource is Map<String, dynamic>
          ? ProductSource(
              labelTr: rawSource['label_tr'] as String? ?? 'Etiket Verisi',
              isVerified: (rawSource['verification'] as String?) == 'curated',
              attribution: rawSource['attribution'] as String?,
            )
          : const ProductSource(labelTr: 'Etiket Verisi', isVerified: false),
      scores: rawScores is Map<String, dynamic>
          ? ProductScores.fromJson(rawScores)
          : null,
      comparisonBasis: rawBasis == null ? null : _parseBasis(rawBasis),
      nutrition: rawNut is Map<String, dynamic> ? _parseNut(rawNut) : null,
      packLabelTr: json['pack_label_tr'] as String?,
      packNutrition: rawPackNut is Map<String, dynamic>
          ? _parseNut(rawPackNut)
          : null,
      additiveCount: (json['additive_count'] as num?)?.toInt() ?? 0,
      ingredientsCount: (json['ingredients_count'] as num?)?.toInt() ?? 0,
    );
  }
}

/// `POST /v1/compare` yanıt modeli (herhangi 2 ürünün yan yana kıyası).
class DirectComparisonResult {
  const DirectComparisonResult({
    required this.productA,
    required this.productB,
    required this.unitsCompatible,
    this.comparisonBasis,
    required this.unitCompatibilityNoteTr,
    this.nutritionDiffBMinusA,
    this.packNutritionDiffBMinusA,
    this.ingredientDiffBVsA,
    this.ingredientDiffAVsB,
    required this.disclaimerTr,
  });

  final ComparedProductSummary productA;
  final ComparedProductSummary productB;
  final bool unitsCompatible;
  final NutritionBasis? comparisonBasis;
  final String unitCompatibilityNoteTr;
  final NutritionDiff? nutritionDiffBMinusA;
  final NutritionDiff? packNutritionDiffBMinusA;
  final IngredientDiff? ingredientDiffBVsA;
  final IngredientDiff? ingredientDiffAVsB;
  final String disclaimerTr;

  bool get hasAnyNutrition =>
      productA.nutrition != null || productB.nutrition != null;

  bool get hasBothPackNutrition =>
      productA.packNutrition != null && productB.packNutrition != null;

  factory DirectComparisonResult.fromJson(Map<String, dynamic> json) {
    final rawBasis = json['comparison_basis'] as String?;
    final rawNutDiff = json['nutrition_diff_b_minus_a'];
    final rawPackDiff = json['pack_nutrition_diff_b_minus_a'];
    final rawIngBA = json['ingredient_diff_b_vs_a'];
    final rawIngAB = json['ingredient_diff_a_vs_b'];

    return DirectComparisonResult(
      productA: ComparedProductSummary.fromJson(
        json['product_a'] as Map<String, dynamic>? ?? const {},
      ),
      productB: ComparedProductSummary.fromJson(
        json['product_b'] as Map<String, dynamic>? ?? const {},
      ),
      unitsCompatible: json['units_compatible'] as bool? ?? false,
      comparisonBasis: rawBasis == null ? null : _parseBasis(rawBasis),
      unitCompatibilityNoteTr:
          json['unit_compatibility_note_tr'] as String? ?? '',
      nutritionDiffBMinusA: rawNutDiff is Map<String, dynamic>
          ? NutritionDiff.fromJson(rawNutDiff)
          : null,
      packNutritionDiffBMinusA: rawPackDiff is Map<String, dynamic>
          ? NutritionDiff.fromJson(rawPackDiff)
          : null,
      ingredientDiffBVsA: rawIngBA is Map<String, dynamic>
          ? IngredientDiff.fromJson(rawIngBA)
          : null,
      ingredientDiffAVsB: rawIngAB is Map<String, dynamic>
          ? IngredientDiff.fromJson(rawIngAB)
          : null,
      disclaimerTr:
          json['disclaimer_tr'] as String? ??
          'Bu karşılaştırma güvenlik garantisi veya tıbbi tavsiye değildir.',
    );
  }
}

AnalysisStatus _parseStatus(String? raw) => switch (raw) {
  'CONFLICT' => AnalysisStatus.conflict,
  'TRACE_WARNING' => AnalysisStatus.traceWarning,
  'NO_CONFLICT_FOUND' => AnalysisStatus.noConflictFound,
  _ => AnalysisStatus.uncertain,
};

NutritionBasis _parseBasis(String raw) => switch (raw) {
  'per_100ml' => NutritionBasis.per100ml,
  'per_serving' => NutritionBasis.perServing,
  _ => NutritionBasis.per100g,
};

NutritionInfo _parseNut(Map<String, dynamic> json) {
  return NutritionInfo(
    basis: _parseBasis(json['basis'] as String? ?? 'per_100g'),
    servingLabel: json['serving_label'] as String?,
    energyKcal: (json['energy_kcal'] as num?)?.toDouble(),
    fatG: (json['fat_g'] as num?)?.toDouble(),
    saturatedFatG: (json['saturated_fat_g'] as num?)?.toDouble(),
    carbohydratesG: (json['carbohydrates_g'] as num?)?.toDouble(),
    sugarsG: (json['sugars_g'] as num?)?.toDouble(),
    fiberG: (json['fiber_g'] as num?)?.toDouble(),
    proteinG: (json['protein_g'] as num?)?.toDouble(),
    saltG: (json['salt_g'] as num?)?.toDouble(),
  );
}
