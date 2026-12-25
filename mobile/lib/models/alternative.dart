import 'analysis_result.dart';
import 'enums.dart';
import 'product.dart';

/// Uygulamada alternatif karşılaştırması ve ürün ekleme için standart kategoriler.
class ProductCategoryOption {
  const ProductCategoryOption({
    required this.tag,
    required this.labelTr,
  });

  final String tag;
  final String labelTr;

  static const List<ProductCategoryOption> standard = [
    ProductCategoryOption(tag: 'en:biscuits', labelTr: 'Bisküvi ve Gofret'),
    ProductCategoryOption(tag: 'en:chocolates', labelTr: 'Çikolata ve Kakao Bar'),
    ProductCategoryOption(
      tag: 'en:dairy',
      labelTr: 'Süt Ürünleri ve Bitkisel İçecekler',
    ),
    ProductCategoryOption(
      tag: 'en:breads',
      labelTr: 'Ekmek, Kraker ve Tahıl Patlağı',
    ),
  ];

  static String labelFor(String? rawTag) {
    if (rawTag == null || rawTag.trim().isEmpty) return 'Kategori belirtilmemiş';
    final lower = rawTag.trim().toLowerCase();
    for (final opt in standard) {
      if (opt.tag == lower) return opt.labelTr;
    }
    return lower.replaceFirst('en:', '').replaceAll('-', ' ');
  }
}

/// Marka bazlı birebir aynı ürün karşılaştırma grubu (ör. 200 ml Sade Süt).
class ProductGroupOption {
  const ProductGroupOption({
    required this.key,
    required this.nameTr,
    required this.parentCategoryTag,
    required this.expectedUnit,
    this.targetPackValue,
    this.packTolerancePct = 25.0,
  });

  final String key;
  final String nameTr;
  final String parentCategoryTag;
  final String expectedUnit;
  final double? targetPackValue;
  final double packTolerancePct;

  static const List<ProductGroupOption> standard = [
    ProductGroupOption(
      key: 'milk_plain_200ml',
      nameTr: '200 ml Sade Süt',
      parentCategoryTag: 'en:dairy',
      expectedUnit: 'ml',
      targetPackValue: 200,
    ),
    ProductGroupOption(
      key: 'milk_plain_1l',
      nameTr: '1 L Sade Süt',
      parentCategoryTag: 'en:dairy',
      expectedUnit: 'ml',
      targetPackValue: 1000,
    ),
    ProductGroupOption(
      key: 'milk_cocoa_200ml',
      nameTr: '200 ml Kakaolu Süt',
      parentCategoryTag: 'en:dairy',
      expectedUnit: 'ml',
      targetPackValue: 200,
    ),
    ProductGroupOption(
      key: 'biscuit_cocoa_classic',
      nameTr: 'Kakaolu Bisküvi ve Gofret',
      parentCategoryTag: 'en:biscuits',
      expectedUnit: 'g',
      targetPackValue: 145,
      packTolerancePct: 35,
    ),
    ProductGroupOption(
      key: 'chocolate_dark',
      nameTr: 'Bitter Çikolata',
      parentCategoryTag: 'en:chocolates',
      expectedUnit: 'g',
      targetPackValue: 75,
      packTolerancePct: 40,
    ),
    ProductGroupOption(
      key: 'cracker_bread',
      nameTr: 'Kraker, Grissini ve Gevrek',
      parentCategoryTag: 'en:breads',
      expectedUnit: 'g',
      targetPackValue: 100,
      packTolerancePct: 60,
    ),
  ];

  static ProductGroupOption? findByKey(String? rawKey) {
    if (rawKey == null || rawKey.trim().isEmpty) return null;
    final lower = rawKey.trim().toLowerCase();
    for (final opt in standard) {
      if (opt.key == lower) return opt;
    }
    return null;
  }

  factory ProductGroupOption.fromJson(Map<String, dynamic> json) {
    return ProductGroupOption(
      key: json['key'] as String? ?? '',
      nameTr: json['name_tr'] as String? ?? 'Ürün Grubu',
      parentCategoryTag: json['parent_category_tag'] as String? ?? 'en:dairy',
      expectedUnit: json['expected_unit'] as String? ?? 'g',
      targetPackValue: (json['target_pack_value'] as num?)?.toDouble(),
      packTolerancePct: (json['pack_tolerance_pct'] as num?)?.toDouble() ?? 25.0,
    );
  }
}

/// Kullanıcının marka/alternatif sıralama önceliği.
enum AlternativeSortBy {
  nutriscore,
  fat,
  sugars,
  protein,
  salt,
  additives,
}

extension AlternativeSortByX on AlternativeSortBy {
  String get apiValue => switch (this) {
    AlternativeSortBy.nutriscore => 'nutriscore',
    AlternativeSortBy.fat => 'fat',
    AlternativeSortBy.sugars => 'sugars',
    AlternativeSortBy.protein => 'protein',
    AlternativeSortBy.salt => 'salt',
    AlternativeSortBy.additives => 'additives',
  };

  String get labelTr => switch (this) {
    AlternativeSortBy.nutriscore => 'Nutri-Score',
    AlternativeSortBy.fat => 'En az yağ',
    AlternativeSortBy.sugars => 'En az şeker',
    AlternativeSortBy.protein => 'En yüksek protein',
    AlternativeSortBy.salt => 'En az tuz',
    AlternativeSortBy.additives => 'En az katkı',
  };

  static AlternativeSortBy fromApi(String? raw) => switch (raw) {
    'fat' => AlternativeSortBy.fat,
    'sugars' => AlternativeSortBy.sugars,
    'protein' => AlternativeSortBy.protein,
    'salt' => AlternativeSortBy.salt,
    'additives' => AlternativeSortBy.additives,
    _ => AlternativeSortBy.nutriscore,
  };
}

/// Aynı ölçü temelinde `(aday - hedef)` besin farkları.
class NutritionDiff {
  const NutritionDiff({
    this.energyKcal,
    this.fatG,
    this.saturatedFatG,
    this.carbohydratesG,
    this.sugarsG,
    this.fiberG,
    this.proteinG,
    this.saltG,
  });

  final double? energyKcal;
  final double? fatG;
  final double? saturatedFatG;
  final double? carbohydratesG;
  final double? sugarsG;
  final double? fiberG;
  final double? proteinG;
  final double? saltG;

  factory NutritionDiff.fromJson(Map<String, dynamic> json) {
    return NutritionDiff(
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
}

/// İki marka arasındaki deterministik içerik ve katkı (E-kod) farkı.
class IngredientDiff {
  const IngredientDiff({
    this.absentInCandidateTr = const <String>[],
    this.extraInCandidateTr = const <String>[],
    this.additiveCountTarget = 0,
    this.additiveCountCandidate = 0,
    this.highlightsTr = const <String>[],
  });

  final List<String> absentInCandidateTr;
  final List<String> extraInCandidateTr;
  final int additiveCountTarget;
  final int additiveCountCandidate;
  final List<String> highlightsTr;

  factory IngredientDiff.fromJson(Map<String, dynamic> json) {
    final rawAbsent = json['absent_in_candidate_tr'];
    final rawExtra = json['extra_in_candidate_tr'];
    final rawHighlights = json['highlights_tr'];
    return IngredientDiff(
      absentInCandidateTr: rawAbsent is List
          ? rawAbsent.whereType<String>().toList()
          : const <String>[],
      extraInCandidateTr: rawExtra is List
          ? rawExtra.whereType<String>().toList()
          : const <String>[],
      additiveCountTarget: (json['additive_count_target'] as num?)?.toInt() ?? 0,
      additiveCountCandidate:
          (json['additive_count_candidate'] as num?)?.toInt() ?? 0,
      highlightsTr: rawHighlights is List
          ? rawHighlights.whereType<String>().toList()
          : const <String>[],
    );
  }
}

/// Elenen adayların şeffaf dökümü.
class ExcludedCounts {
  const ExcludedCounts({
    this.conflict = 0,
    this.traceWarning = 0,
    this.uncertain = 0,
    this.insufficientData = 0,
  });

  final int conflict;
  final int traceWarning;
  final int uncertain;
  final int insufficientData;

  int get total => conflict + traceWarning + uncertain + insufficientData;

  factory ExcludedCounts.fromJson(Map<String, dynamic> json) {
    return ExcludedCounts(
      conflict: (json['conflict'] as num?)?.toInt() ?? 0,
      traceWarning: (json['trace_warning'] as num?)?.toInt() ?? 0,
      uncertain: (json['uncertain'] as num?)?.toInt() ?? 0,
      insufficientData: (json['insufficient_data'] as num?)?.toInt() ?? 0,
    );
  }
}

/// Kullanıcının kısıtlamalarıyla çelişmeyen tekil alternatif / marka satırı.
class AlternativeProductItem {
  const AlternativeProductItem({
    required this.barcode,
    required this.name,
    this.brand,
    this.categoryTag,
    this.productGroupKey,
    this.quantityValue,
    this.quantityUnit,
    required this.dataQuality,
    this.nutrition,
    this.nutritionDiff,
    this.packLabelTr,
    this.packNutrition,
    this.packNutritionDiff,
    this.additiveCount = 0,
    this.ingredientDiff,
    this.scores,
    required this.source,
    required this.hasCrossContaminationInfo,
    required this.notesTr,
  });

  final String barcode;
  final String name;
  final String? brand;
  final String? categoryTag;
  final String? productGroupKey;
  final double? quantityValue;
  final String? quantityUnit;
  final ProductDataQuality dataQuality;
  final NutritionInfo? nutrition;
  final NutritionDiff? nutritionDiff;
  final String? packLabelTr;
  final NutritionInfo? packNutrition;
  final NutritionDiff? packNutritionDiff;
  final int additiveCount;
  final IngredientDiff? ingredientDiff;
  final ProductScores? scores;
  final ProductSource source;
  final bool hasCrossContaminationInfo;
  final List<String> notesTr;

  factory AlternativeProductItem.fromJson(Map<String, dynamic> json) {
    final rawQuality = json['data_quality'];
    final rawNutrition = json['nutrition'];
    final rawDiff = json['nutrition_diff'];
    final rawPackNutrition = json['pack_nutrition'];
    final rawPackDiff = json['pack_nutrition_diff'];
    final rawIngredientDiff = json['ingredient_diff'];
    final rawScores = json['scores'];
    final rawSource = json['source'];
    final rawNotes = json['notes_tr'];

    return AlternativeProductItem(
      barcode: json['barcode'] as String? ?? '',
      name: json['name'] as String? ?? 'Ürün',
      brand: json['brand'] as String?,
      categoryTag: json['category_tag'] as String?,
      productGroupKey: json['product_group_key'] as String?,
      quantityValue: (json['quantity_value'] as num?)?.toDouble(),
      quantityUnit: json['quantity_unit'] as String?,
      dataQuality: rawQuality is Map<String, dynamic>
          ? ProductDataQuality.fromJson(rawQuality)
          : const ProductDataQuality(
              ingredients: DataQualityLevel.sufficient,
              nutrition: DataQualityLevel.partial,
              issues: <String>[],
            ),
      nutrition: rawNutrition is Map<String, dynamic>
          ? _parseNutrition(rawNutrition)
          : null,
      nutritionDiff: rawDiff is Map<String, dynamic>
          ? NutritionDiff.fromJson(rawDiff)
          : null,
      packLabelTr: json['pack_label_tr'] as String?,
      packNutrition: rawPackNutrition is Map<String, dynamic>
          ? _parseNutrition(rawPackNutrition)
          : null,
      packNutritionDiff: rawPackDiff is Map<String, dynamic>
          ? NutritionDiff.fromJson(rawPackDiff)
          : null,
      additiveCount: (json['additive_count'] as num?)?.toInt() ?? 0,
      ingredientDiff: rawIngredientDiff is Map<String, dynamic>
          ? IngredientDiff.fromJson(rawIngredientDiff)
          : null,
      scores: rawScores is Map<String, dynamic>
          ? ProductScores.fromJson(rawScores)
          : null,
      source: rawSource is Map<String, dynamic>
          ? ProductSource(
              labelTr: rawSource['label_tr'] as String? ?? 'Katalog',
              isVerified: (rawSource['verification'] as String?) == 'curated',
              attribution: rawSource['attribution'] as String?,
            )
          : const ProductSource(labelTr: 'Katalog', isVerified: false),
      hasCrossContaminationInfo:
          json['has_cross_contamination_info'] as bool? ?? false,
      notesTr: rawNotes is List
          ? rawNotes.whereType<String>().toList()
          : const <String>[],
    );
  }
}

/// Alternatif / marka karşılaştırma uç noktası yanıt modeli.
class AlternativesComparison {
  const AlternativesComparison({
    this.comparisonMode = 'category',
    this.productGroup,
    this.sortBy = AlternativeSortBy.nutriscore,
    this.targetBarcode,
    this.targetName,
    this.targetBrand,
    this.targetNutrition,
    this.targetPackLabelTr,
    this.targetPackNutrition,
    this.targetAdditiveCount,
    this.categoryTag,
    this.categoryLabelTr,
    this.comparisonBasis,
    required this.rankingCriteriaTr,
    required this.alternatives,
    required this.excludedCount,
    required this.messageTr,
  });

  final String comparisonMode; // 'brand_group' | 'category'
  final ProductGroupOption? productGroup;
  final AlternativeSortBy sortBy;
  final String? targetBarcode;
  final String? targetName;
  final String? targetBrand;
  final NutritionInfo? targetNutrition;
  final String? targetPackLabelTr;
  final NutritionInfo? targetPackNutrition;
  final int? targetAdditiveCount;
  final String? categoryTag;
  final String? categoryLabelTr;
  final NutritionBasis? comparisonBasis;
  final String rankingCriteriaTr;
  final List<AlternativeProductItem> alternatives;
  final ExcludedCounts excludedCount;
  final String messageTr;

  bool get isBrandGroupMode => comparisonMode == 'brand_group';

  bool get hasPackNutrition =>
      targetPackNutrition != null ||
      alternatives.any((a) => a.packNutrition != null);

  factory AlternativesComparison.fromJson(Map<String, dynamic> json) {
    final rawAlts = json['alternatives'];
    final rawExcluded = json['excluded_count'];
    final rawBasis = json['comparison_basis'] as String?;
    final rawGroup = json['product_group'];
    final rawTargetNut = json['target_nutrition'];
    final rawTargetPackNut = json['target_pack_nutrition'];

    return AlternativesComparison(
      comparisonMode: json['comparison_mode'] as String? ?? 'category',
      productGroup: rawGroup is Map<String, dynamic>
          ? ProductGroupOption.fromJson(rawGroup)
          : null,
      sortBy: AlternativeSortByX.fromApi(json['sort_by'] as String?),
      targetBarcode: json['target_barcode'] as String?,
      targetName: json['target_name'] as String?,
      targetBrand: json['target_brand'] as String?,
      targetNutrition: rawTargetNut is Map<String, dynamic>
          ? _parseNutrition(rawTargetNut)
          : null,
      targetPackLabelTr: json['target_pack_label_tr'] as String?,
      targetPackNutrition: rawTargetPackNut is Map<String, dynamic>
          ? _parseNutrition(rawTargetPackNut)
          : null,
      targetAdditiveCount: (json['target_additive_count'] as num?)?.toInt(),
      categoryTag: json['category_tag'] as String?,
      categoryLabelTr: json['category_label_tr'] as String?,
      comparisonBasis: rawBasis == null ? null : _parseBasis(rawBasis),
      rankingCriteriaTr:
          json['ranking_criteria_tr'] as String? ??
          'Nutri-Score, şeker, doymuş yağ ve tuz değerlerine göre sıralandı.',
      alternatives: rawAlts is List
          ? rawAlts
              .whereType<Map<String, dynamic>>()
              .map(AlternativeProductItem.fromJson)
              .toList()
          : const <AlternativeProductItem>[],
      excludedCount: rawExcluded is Map<String, dynamic>
          ? ExcludedCounts.fromJson(rawExcluded)
          : const ExcludedCounts(),
      messageTr:
          json['message_tr'] as String? ??
          'Bu liste bir karşılaştırmadır; güvenlik garantisi değildir.',
    );
  }
}

/// `POST /v1/products` ile moderasyon kuyruğuna gönderilen ürün katkısının yanıtı.
class ProductContributionResult {
  const ProductContributionResult({
    required this.product,
    required this.savedToSupabase,
    required this.messageTr,
    this.submissionId,
    this.moderationStatus = 'pending',
    this.precheckWarningsTr = const <String>[],
  });

  final Product product;
  final bool savedToSupabase;
  final String messageTr;
  final String? submissionId;
  final String moderationStatus; // 'pending' | 'approved'
  final List<String> precheckWarningsTr;

  bool get isPendingModeration => moderationStatus != 'approved';

  factory ProductContributionResult.fromJson(Map<String, dynamic> json) {
    final rawProduct = json['product'] as Map<String, dynamic>? ?? const {};
    final rawPrecheck = json['precheck'] as Map<String, dynamic>?;
    final rawWarnings = rawPrecheck?['warnings_tr'];
    return ProductContributionResult(
      product: Product.fromJson(rawProduct),
      savedToSupabase: json['saved_to_supabase'] as bool? ?? false,
      messageTr:
          json['message_tr'] as String? ?? 'Ürün inceleme kuyruğuna alındı.',
      submissionId: json['submission_id'] as String?,
      moderationStatus: json['moderation_status'] as String? ?? 'pending',
      precheckWarningsTr: rawWarnings is List
          ? rawWarnings.whereType<String>().toList()
          : const <String>[],
    );
  }
}

NutritionBasis _parseBasis(String raw) => switch (raw) {
  'per_100ml' => NutritionBasis.per100ml,
  'per_serving' => NutritionBasis.perServing,
  _ => NutritionBasis.per100g,
};

NutritionInfo _parseNutrition(Map<String, dynamic> json) {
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
