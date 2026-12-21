import 'analysis_result.dart';
import 'enums.dart';

/// Ürünün paket miktarı ve normalize edilmiş birimi (`g` veya `ml`).
class ProductQuantity {
  const ProductQuantity({
    this.value,
    this.unit,
    this.raw,
  });

  final double? value;
  final String? unit;
  final String? raw;

  String? get displayText {
    if (raw != null && raw!.isNotEmpty) return raw;
    if (value != null && unit != null) {
      final formatted = value! == value!.roundToDouble()
          ? value!.toInt().toString()
          : value!.toString();
      return '$formatted $unit';
    }
    return null;
  }

  factory ProductQuantity.fromJson(Map<String, dynamic> json) {
    return ProductQuantity(
      value: (json['value'] as num?)?.toDouble(),
      unit: json['unit'] as String?,
      raw: json['raw'] as String?,
    );
  }
}

/// Open Food Facts'ten gelen beyan edilmiş alerjen veya iz uyarısı.
class DeclaredAllergen {
  const DeclaredAllergen({
    required this.code,
    required this.labelTr,
    required this.isTrace,
    required this.source,
  });

  final String code;
  final String labelTr;
  final bool isTrace;
  final String source;

  factory DeclaredAllergen.fromJson(Map<String, dynamic> json) {
    return DeclaredAllergen(
      code: json['code'] as String? ?? 'unknown',
      labelTr: json['label_tr'] as String? ?? 'Bilinmeyen alerjen',
      isTrace: (json['type'] as String?) == 'traces',
      source: json['source'] as String? ?? 'off_tags',
    );
  }
}

/// Open Food Facts kaynaklı genel skorlar (Nutri-Score, NOVA).
class ProductScores {
  const ProductScores({
    this.nutriScoreGrade,
    this.novaGroup,
    required this.source,
  });

  final String? nutriScoreGrade;
  final int? novaGroup;
  final String source;

  factory ProductScores.fromJson(Map<String, dynamic> json) {
    return ProductScores(
      nutriScoreGrade: json['nutriscore_grade'] as String?,
      novaGroup: (json['nova_group'] as num?)?.toInt(),
      source: json['source'] as String? ?? 'open_food_facts',
    );
  }
}

/// İki boyutlu veri yeterliliği: içerik ve besin değerleri ayrı izlenir.
class ProductDataQuality {
  const ProductDataQuality({
    required this.ingredients,
    required this.nutrition,
    required this.issues,
  });

  final DataQualityLevel ingredients;
  final DataQualityLevel nutrition;
  final List<String> issues;

  factory ProductDataQuality.fromJson(Map<String, dynamic> json) {
    final rawIssues = json['issues'];
    return ProductDataQuality(
      ingredients: _parseQuality(json['ingredients'] as String?),
      nutrition: _parseQuality(json['nutrition'] as String?),
      issues: rawIssues is List
          ? rawIssues.whereType<String>().toList()
          : const <String>[],
    );
  }

  static DataQualityLevel _parseQuality(String? raw) => switch (raw) {
    'sufficient' => DataQualityLevel.sufficient,
    'partial' => DataQualityLevel.partial,
    _ => DataQualityLevel.insufficient,
  };
}

/// Backend `GET /v1/products/{barcode}` uç noktasından dönen ürün modeli.
class Product {
  const Product({
    required this.barcode,
    required this.name,
    this.brand,
    this.categoryTag,
    this.productGroupKey,
    this.quantity,
    this.ingredientsText,
    this.ingredientsLang,
    required this.declaredAllergens,
    required this.nutrition,
    this.scores,
    required this.dataQuality,
    required this.source,
    required this.cached,
  });

  final String barcode;
  final String name;
  final String? brand;
  final String? categoryTag;
  final String? productGroupKey;
  final ProductQuantity? quantity;
  final String? ingredientsText;
  final String? ingredientsLang;
  final List<DeclaredAllergen> declaredAllergens;
  final List<NutritionInfo> nutrition;
  final ProductScores? scores;
  final ProductDataQuality dataQuality;
  final ProductSource source;
  final bool cached;

  bool get hasIngredients =>
      ingredientsText != null && ingredientsText!.trim().isNotEmpty;

  List<DeclaredAllergen> get containsAllergens =>
      declaredAllergens.where((a) => !a.isTrace).toList();

  List<DeclaredAllergen> get traceAllergens =>
      declaredAllergens.where((a) => a.isTrace).toList();

  factory Product.fromJson(Map<String, dynamic> json) {
    final rawQuantity = json['quantity'];
    final rawAllergens = json['declared_allergens'];
    final rawNutrition = json['nutrition'];
    final rawScores = json['scores'];
    final rawQuality = json['data_quality'];
    final rawSource = json['source'];

    return Product(
      barcode: json['barcode'] as String? ?? '',
      name: json['name'] as String? ?? 'İsimsiz Ürün',
      brand: json['brand'] as String?,
      categoryTag: json['category_tag'] as String?,
      productGroupKey: json['product_group_key'] as String?,
      quantity: rawQuantity is Map<String, dynamic>
          ? ProductQuantity.fromJson(rawQuantity)
          : null,
      ingredientsText: json['ingredients_text'] as String?,
      ingredientsLang: json['ingredients_lang'] as String?,
      declaredAllergens: rawAllergens is List
          ? rawAllergens
              .whereType<Map<String, dynamic>>()
              .map(DeclaredAllergen.fromJson)
              .toList()
          : const <DeclaredAllergen>[],
      nutrition: rawNutrition is List
          ? rawNutrition
              .whereType<Map<String, dynamic>>()
              .map(_nutritionFromJson)
              .toList()
          : const <NutritionInfo>[],
      scores: rawScores is Map<String, dynamic>
          ? ProductScores.fromJson(rawScores)
          : null,
      dataQuality: rawQuality is Map<String, dynamic>
          ? ProductDataQuality.fromJson(rawQuality)
          : const ProductDataQuality(
              ingredients: DataQualityLevel.insufficient,
              nutrition: DataQualityLevel.insufficient,
              issues: <String>[],
            ),
      source: rawSource is Map<String, dynamic>
          ? ProductSource(
              labelTr: rawSource['label_tr'] as String? ?? 'Open Food Facts',
              isVerified: (rawSource['verification'] as String?) == 'curated',
              attribution: rawSource['attribution'] as String?,
              lastUpdatedTr: _formatIsoDate(rawSource['last_modified'] as String?),
            )
          : const ProductSource(
              labelTr: 'Open Food Facts',
              isVerified: false,
            ),
      cached: json['cached'] as bool? ?? false,
    );
  }

  static NutritionInfo _nutritionFromJson(Map<String, dynamic> json) {
    final basis = switch (json['basis'] as String?) {
      'per_100ml' => NutritionBasis.per100ml,
      'per_serving' => NutritionBasis.perServing,
      _ => NutritionBasis.per100g,
    };

    return NutritionInfo(
      basis: basis,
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

  static String? _formatIsoDate(String? iso) {
    if (iso == null || iso.isEmpty) return null;
    final parsed = DateTime.tryParse(iso);
    if (parsed == null) return iso;
    final day = parsed.day.toString().padLeft(2, '0');
    final month = parsed.month.toString().padLeft(2, '0');
    return '$day.$month.${parsed.year}';
  }
}
