import 'enums.dart';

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
/// Aşama 2 ve 5'te backend'in `POST /v1/analyses` yanıtıyla eşleşecek.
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
}
