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

/// Kullanıcının kısıtlamalarıyla çelişmeyen tekil alternatif ürün satırı.
class AlternativeProductItem {
  const AlternativeProductItem({
    required this.barcode,
    required this.name,
    this.brand,
    this.categoryTag,
    required this.dataQuality,
    this.nutrition,
    this.nutritionDiff,
    this.scores,
    required this.source,
    required this.hasCrossContaminationInfo,
    required this.notesTr,
  });

  final String barcode;
  final String name;
  final String? brand;
  final String? categoryTag;
  final ProductDataQuality dataQuality;
  final NutritionInfo? nutrition;
  final NutritionDiff? nutritionDiff;
  final ProductScores? scores;
  final ProductSource source;
  final bool hasCrossContaminationInfo;
  final List<String> notesTr;

  factory AlternativeProductItem.fromJson(Map<String, dynamic> json) {
    final rawQuality = json['data_quality'];
    final rawNutrition = json['nutrition'];
    final rawDiff = json['nutrition_diff'];
    final rawScores = json['scores'];
    final rawSource = json['source'];
    final rawNotes = json['notes_tr'];

    return AlternativeProductItem(
      barcode: json['barcode'] as String? ?? '',
      name: json['name'] as String? ?? 'Ürün',
      brand: json['brand'] as String?,
      categoryTag: json['category_tag'] as String?,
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

/// Alternatif karşılaştırma uç noktası yanıt modeli.
class AlternativesComparison {
  const AlternativesComparison({
    this.targetBarcode,
    this.targetName,
    this.categoryTag,
    this.categoryLabelTr,
    this.comparisonBasis,
    required this.rankingCriteriaTr,
    required this.alternatives,
    required this.excludedCount,
    required this.messageTr,
  });

  final String? targetBarcode;
  final String? targetName;
  final String? categoryTag;
  final String? categoryLabelTr;
  final NutritionBasis? comparisonBasis;
  final String rankingCriteriaTr;
  final List<AlternativeProductItem> alternatives;
  final ExcludedCounts excludedCount;
  final String messageTr;

  factory AlternativesComparison.fromJson(Map<String, dynamic> json) {
    final rawAlts = json['alternatives'];
    final rawExcluded = json['excluded_count'];
    final rawBasis = json['comparison_basis'] as String?;

    return AlternativesComparison(
      targetBarcode: json['target_barcode'] as String?,
      targetName: json['target_name'] as String?,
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

/// `POST /v1/products` ile kaydedilen ürün katkısının yanıtı.
class ProductContributionResult {
  const ProductContributionResult({
    required this.product,
    required this.savedToSupabase,
    required this.messageTr,
  });

  final Product product;
  final bool savedToSupabase;
  final String messageTr;

  factory ProductContributionResult.fromJson(Map<String, dynamic> json) {
    final rawProduct = json['product'] as Map<String, dynamic>? ?? const {};
    return ProductContributionResult(
      product: Product.fromJson(rawProduct),
      savedToSupabase: json['saved_to_supabase'] as bool? ?? false,
      messageTr:
          json['message_tr'] as String? ?? 'Ürün kataloğa kaydedildi.',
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
