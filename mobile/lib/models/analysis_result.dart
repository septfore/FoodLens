import 'enums.dart';
import 'user_restriction.dart';

/// Ürün verisinin nereden geldiğini ve doğrulanma durumunu tutar.
class ProductSource {
  const ProductSource({
    required this.labelTr,
    required this.isVerified,
    this.attribution,
    this.lastUpdatedTr,
  });

  final String labelTr;
  final bool isVerified;
  final String? attribution;
  final String? lastUpdatedTr;
}

/// Bir kısıtlamanın neden tetiklendiğini gösteren somut kanıt.
class FindingEvidence {
  const FindingEvidence({
    required this.matchedText,
    required this.sourceLabelTr,
    required this.ruleLabelTr,
  });

  final String matchedText;
  final String sourceLabelTr;
  final String ruleLabelTr;

  factory FindingEvidence.fromJson(Map<String, dynamic> json) {
    return FindingEvidence(
      matchedText: json['matched_text'] as String? ?? '',
      sourceLabelTr: json['source_label_tr'] as String? ?? '',
      ruleLabelTr: json['rule_label_tr'] as String? ?? '',
    );
  }
}

/// Kullanıcının tek bir kısıtlaması için analiz bulgusu.
class RestrictionFinding {
  const RestrictionFinding({
    required this.restrictionNameTr,
    required this.kind,
    required this.status,
    required this.evidence,
  });

  final String restrictionNameTr;
  final RestrictionKind kind;
  final AnalysisStatus status;
  final List<FindingEvidence> evidence;

  factory RestrictionFinding.fromJson(Map<String, dynamic> json) {
    final rawEv = json['evidence'];
    return RestrictionFinding(
      restrictionNameTr: json['restriction_name_tr'] as String? ?? 'Kısıtlama',
      kind: restrictionKindFromApi(json['kind'] as String?),
      status: _statusFromApi(json['status'] as String?),
      evidence: rawEv is List
          ? rawEv
              .whereType<Map<String, dynamic>>()
              .map(FindingEvidence.fromJson)
              .toList()
          : const <FindingEvidence>[],
    );
  }
}

/// Ayrıştırılmış tek bir içerik maddesi.
class IngredientItem {
  const IngredientItem({
    required this.rawText,
    required this.recognized,
    this.functionCategoryTr,
    this.explanationTr,
  });

  final String rawText;
  final bool recognized;
  final String? functionCategoryTr;
  final String? explanationTr;

  factory IngredientItem.fromJson(Map<String, dynamic> json) {
    return IngredientItem(
      rawText: json['raw_text'] as String? ?? '',
      recognized: json['recognized'] as bool? ?? false,
      functionCategoryTr: json['function_category_tr'] as String?,
      explanationTr: json['explanation_tr'] as String?,
    );
  }
}

/// Besin değerleri satırı; hangi temele göre verildiği (`basis`) zorunludur.
class NutritionInfo {
  const NutritionInfo({
    required this.basis,
    this.servingLabel,
    this.energyKcal,
    this.fatG,
    this.saturatedFatG,
    this.carbohydratesG,
    this.sugarsG,
    this.fiberG,
    this.proteinG,
    this.saltG,
  });

  final NutritionBasis basis;
  final String? servingLabel;
  final double? energyKcal;
  final double? fatG;
  final double? saturatedFatG;
  final double? carbohydratesG;
  final double? sugarsG;
  final double? fiberG;
  final double? proteinG;
  final double? saltG;
}

/// Bir ürün analizinin tüm ayrıntılarını tutan ana model.
class AnalysisResult {
  const AnalysisResult({
    required this.id,
    required this.productName,
    this.brand,
    this.barcode,
    required this.inputType,
    required this.overallStatus,
    required this.findings,
    required this.ingredients,
    required this.unknownIngredients,
    required this.ingredientQuality,
    required this.nutritionQuality,
    required this.qualityIssues,
    required this.source,
    required this.hasCrossContaminationInfo,
    this.traceNoticeTr,
    this.nutrition,
    this.nutriScoreGrade,
    this.novaGroup,
    required this.createdAtTr,
    required this.disclaimerTr,
    this.rulesVersion,
  });

  final String id;
  final String productName;
  final String? brand;
  final String? barcode;
  final AnalysisInputType inputType;
  final AnalysisStatus overallStatus;
  final List<RestrictionFinding> findings;
  final List<IngredientItem> ingredients;
  final List<String> unknownIngredients;
  final DataQualityLevel ingredientQuality;
  final DataQualityLevel nutritionQuality;
  final List<String> qualityIssues;
  final ProductSource source;
  final bool hasCrossContaminationInfo;
  final String? traceNoticeTr;
  final NutritionInfo? nutrition;
  final String? nutriScoreGrade;
  final int? novaGroup;
  final String createdAtTr;
  final String disclaimerTr;
  final String? rulesVersion;

  factory AnalysisResult.fromJson(Map<String, dynamic> json) {
    final rawFindings = json['restriction_findings'];
    final rawIngredients = json['ingredients'];
    final rawUnknown = json['unknown_ingredients'];
    final rawQuality = json['data_quality'] as Map<String, dynamic>?;
    final rawSource = json['source'] as Map<String, dynamic>?;
    final rawScores = json['scores'] as Map<String, dynamic>?;
    final rawNutrition = json['nutrition'];

    NutritionInfo? primaryNutrition;
    if (rawNutrition is List && rawNutrition.isNotEmpty) {
      final firstMap = rawNutrition
          .whereType<Map<String, dynamic>>()
          .firstOrNull;
      if (firstMap != null) {
        primaryNutrition = _nutritionFromApi(firstMap);
      }
    }

    return AnalysisResult(
      id: json['analysis_id'] as String? ?? '',
      productName: json['product_name'] as String? ?? 'Ürün Analizi',
      brand: json['brand'] as String?,
      barcode: json['barcode'] as String?,
      inputType: _inputTypeFromApi(json['input_type'] as String?),
      overallStatus: _statusFromApi(json['overall_status'] as String?),
      findings: rawFindings is List
          ? rawFindings
              .whereType<Map<String, dynamic>>()
              .map(RestrictionFinding.fromJson)
              .toList()
          : const <RestrictionFinding>[],
      ingredients: rawIngredients is List
          ? rawIngredients
              .whereType<Map<String, dynamic>>()
              .map(IngredientItem.fromJson)
              .toList()
          : const <IngredientItem>[],
      unknownIngredients: rawUnknown is List
          ? rawUnknown.whereType<String>().toList()
          : const <String>[],
      ingredientQuality: _qualityFromApi(rawQuality?['ingredients'] as String?),
      nutritionQuality: _qualityFromApi(rawQuality?['nutrition'] as String?),
      qualityIssues: rawQuality?['issues'] is List
          ? (rawQuality!['issues'] as List<dynamic>)
              .whereType<String>()
              .toList()
          : const <String>[],
      source: ProductSource(
        labelTr: rawSource?['label_tr'] as String? ?? 'Etiket Verisi',
        isVerified: (rawSource?['verification'] as String?) == 'curated',
        attribution: rawSource?['attribution'] as String?,
        lastUpdatedTr: _formatIsoDate(rawSource?['last_modified'] as String?),
      ),
      hasCrossContaminationInfo:
          json['has_cross_contamination_info'] as bool? ?? false,
      traceNoticeTr: json['trace_notice_tr'] as String?,
      nutrition: primaryNutrition,
      nutriScoreGrade: rawScores?['nutriscore_grade'] as String?,
      novaGroup: (rawScores?['nova_group'] as num?)?.toInt(),
      createdAtTr: _formatCreatedTime(json['created_at_utc'] as String?),
      disclaimerTr:
          json['disclaimer_tr'] as String? ??
          'Bu değerlendirme ürün etiketi verisine dayanır, tıbbi tavsiye değildir.',
      rulesVersion: json['rules_version'] as String?,
    );
  }
}

AnalysisStatus _statusFromApi(String? raw) => switch (raw) {
  'CONFLICT' => AnalysisStatus.conflict,
  'TRACE_WARNING' => AnalysisStatus.traceWarning,
  'NO_CONFLICT_FOUND' => AnalysisStatus.noConflictFound,
  _ => AnalysisStatus.uncertain,
};

AnalysisInputType _inputTypeFromApi(String? raw) => switch (raw) {
  'barcode' => AnalysisInputType.barcode,
  'label_photo' => AnalysisInputType.labelPhoto,
  _ => AnalysisInputType.manual,
};

DataQualityLevel _qualityFromApi(String? raw) => switch (raw) {
  'sufficient' => DataQualityLevel.sufficient,
  'partial' => DataQualityLevel.partial,
  _ => DataQualityLevel.insufficient,
};

NutritionInfo _nutritionFromApi(Map<String, dynamic> json) {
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

String? _formatIsoDate(String? iso) {
  if (iso == null || iso.isEmpty) return null;
  final parsed = DateTime.tryParse(iso);
  if (parsed == null) return iso;
  final day = parsed.day.toString().padLeft(2, '0');
  final month = parsed.month.toString().padLeft(2, '0');
  return '$day.$month.${parsed.year}';
}

String _formatCreatedTime(String? iso) {
  final parsed = iso != null ? DateTime.tryParse(iso)?.toLocal() : null;
  if (parsed == null) return 'Az önce';
  final hour = parsed.hour.toString().padLeft(2, '0');
  final minute = parsed.minute.toString().padLeft(2, '0');
  return 'Bugün · $hour:$minute';
}
