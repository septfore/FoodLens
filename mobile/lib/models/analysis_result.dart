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

  Map<String, dynamic> toJson() => {
    'label_tr': labelTr,
    'verification': isVerified ? 'curated' : 'unverified',
    'attribution': attribution,
    'last_updated_tr': lastUpdatedTr,
  };
}

/// Bir kısıtlamanın neden tetiklendiğini gösteren somut kanıt.
class FindingEvidence {
  const FindingEvidence({
    required this.matchedText,
    required this.sourceLabelTr,
    required this.ruleLabelTr,
    this.matchMethod = 'alias',
  });

  final String matchedText;
  final String sourceLabelTr;
  final String ruleLabelTr;
  final String matchMethod;

  factory FindingEvidence.fromJson(Map<String, dynamic> json) {
    return FindingEvidence(
      matchedText: json['matched_text'] as String? ?? '',
      sourceLabelTr: json['source_label_tr'] as String? ?? '',
      ruleLabelTr: json['rule_label_tr'] as String? ?? '',
      matchMethod: json['match_method'] as String? ?? 'alias',
    );
  }

  Map<String, dynamic> toJson() => {
    'matched_text': matchedText,
    'source_label_tr': sourceLabelTr,
    'rule_label_tr': ruleLabelTr,
    'match_method': matchMethod,
  };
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

  Map<String, dynamic> toJson() => {
    'restriction_name_tr': restrictionNameTr,
    'kind': restrictionKindToApi(kind),
    'status': _statusToApi(status),
    'evidence': [for (final ev in evidence) ev.toJson()],
  };
}

/// Ayrıştırılmış tek bir içerik maddesi.
class IngredientItem {
  const IngredientItem({
    required this.rawText,
    required this.recognized,
    this.functionCategoryTr,
    this.explanationTr,
    this.matchMethod = 'alias',
  });

  final String rawText;
  final bool recognized;
  final String? functionCategoryTr;
  final String? explanationTr;
  final String matchMethod;

  bool get isAiAssisted => matchMethod == 'ai';

  factory IngredientItem.fromJson(Map<String, dynamic> json) {
    return IngredientItem(
      rawText: json['raw_text'] as String? ?? '',
      recognized: json['recognized'] as bool? ?? false,
      functionCategoryTr: json['function_category_tr'] as String?,
      explanationTr: json['explanation_tr'] as String?,
      matchMethod: json['match_method'] as String? ?? 'alias',
    );
  }

  Map<String, dynamic> toJson() => {
    'raw_text': rawText,
    'recognized': recognized,
    'function_category_tr': functionCategoryTr,
    'explanation_tr': explanationTr,
    'match_method': matchMethod,
  };
}

/// Yapay zekâ (Gemini) kullanım ve geri dönüş (fallback) bilgisi.
class AiAnalysisInfo {
  const AiAnalysisInfo({
    required this.status,
    required this.reason,
    this.model,
    this.cached = false,
  });

  final String status; // 'used' | 'skipped' | 'failed'
  final String reason;
  final String? model;
  final bool cached;

  String get labelTr {
    if (status == 'used') {
      final cacheNote = cached ? ' · önbellekten' : '';
      return 'Yapay zekâ desteği (Gemini): Kullanıldı$cacheNote · Doğrulanmış sözlükle denetlendi';
    }
    if (status == 'failed') {
      return 'Yapay zekâya erişilemedi · Yalnızca deterministik kural motoruyla analiz edildi';
    }
    if (reason == 'gemini_disabled' || reason == 'gemini_api_key_missing') {
      return 'Deterministik kural motoru (Gemini kapalı)';
    }
    return 'Deterministik kural motoru · Yapay zekâya gerek duyulmadı';
  }

  factory AiAnalysisInfo.fromJson(Map<String, dynamic> json) {
    return AiAnalysisInfo(
      status: json['status'] as String? ?? 'skipped',
      reason: json['reason'] as String? ?? 'deterministic_rule_engine',
      model: json['model'] as String?,
      cached: json['cached'] as bool? ?? false,
    );
  }

  Map<String, dynamic> toJson() => {
    'status': status,
    'reason': reason,
    'model': model,
    'cached': cached,
  };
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

  Map<String, dynamic> toJson() => {
    'basis': _basisToApi(basis),
    'serving_label': servingLabel,
    'energy_kcal': energyKcal,
    'fat_g': fatG,
    'saturated_fat_g': saturatedFatG,
    'carbohydrates_g': carbohydratesG,
    'sugars_g': sugarsG,
    'fiber_g': fiberG,
    'protein_g': proteinG,
    'salt_g': saltG,
  };
}

/// Bir ürün analizinin tüm ayrıntılarını tutan ana model.
class AnalysisResult {
  const AnalysisResult({
    required this.id,
    required this.productName,
    this.brand,
    this.barcode,
    this.categoryTag,
    this.productGroupKey,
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
    this.createdAtIso,
    required this.disclaimerTr,
    this.rulesVersion,
    this.aiInfo,
  });

  final String id;
  final String productName;
  final String? brand;
  final String? barcode;
  final String? categoryTag;
  final String? productGroupKey;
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
  final String? createdAtIso;
  final String disclaimerTr;
  final String? rulesVersion;
  final AiAnalysisInfo? aiInfo;

  AnalysisResult copyWith({
    String? productName,
    String? brand,
    String? categoryTag,
    String? productGroupKey,
    NutritionInfo? nutrition,
    DataQualityLevel? nutritionQuality,
  }) {
    return AnalysisResult(
      id: id,
      productName: productName ?? this.productName,
      brand: brand ?? this.brand,
      barcode: barcode,
      categoryTag: categoryTag ?? this.categoryTag,
      productGroupKey: productGroupKey ?? this.productGroupKey,
      inputType: inputType,
      overallStatus: overallStatus,
      findings: findings,
      ingredients: ingredients,
      unknownIngredients: unknownIngredients,
      ingredientQuality: ingredientQuality,
      nutritionQuality: nutritionQuality ?? this.nutritionQuality,
      qualityIssues: qualityIssues,
      source: source,
      hasCrossContaminationInfo: hasCrossContaminationInfo,
      traceNoticeTr: traceNoticeTr,
      nutrition: nutrition ?? this.nutrition,
      nutriScoreGrade: nutriScoreGrade,
      novaGroup: novaGroup,
      createdAtTr: createdAtTr,
      createdAtIso: createdAtIso,
      disclaimerTr: disclaimerTr,
      rulesVersion: rulesVersion,
      aiInfo: aiInfo,
    );
  }

  /// Yerel cihaz depolamasına anlık görüntü (snapshot) olarak kaydedilebilir JSON.
  Map<String, dynamic> toJson() => {
    'analysis_id': id,
    'product_name': productName,
    'brand': brand,
    'barcode': barcode,
    'category_tag': categoryTag,
    'product_group_key': productGroupKey,
    'input_type': _inputTypeToApi(inputType),
    'overall_status': _statusToApi(overallStatus),
    'restriction_findings': [for (final f in findings) f.toJson()],
    'ingredients': [for (final i in ingredients) i.toJson()],
    'unknown_ingredients': unknownIngredients,
    'data_quality': {
      'ingredients': _qualityToApi(ingredientQuality),
      'nutrition': _qualityToApi(nutritionQuality),
      'issues': qualityIssues,
    },
    'source': source.toJson(),
    'has_cross_contamination_info': hasCrossContaminationInfo,
    'trace_notice_tr': traceNoticeTr,
    'nutrition': nutrition != null ? [nutrition!.toJson()] : <dynamic>[],
    'scores': (nutriScoreGrade != null || novaGroup != null)
        ? {
            'nutriscore_grade': nutriScoreGrade,
            'nova_group': novaGroup,
          }
        : null,
    'created_at_utc': createdAtIso,
    'created_at_tr': createdAtTr,
    'disclaimer_tr': disclaimerTr,
    'rules_version': rulesVersion,
    'ai': aiInfo?.toJson(),
  };

  factory AnalysisResult.fromJson(Map<String, dynamic> json) {
    final rawFindings = json['restriction_findings'];
    final rawIngredients = json['ingredients'];
    final rawUnknown = json['unknown_ingredients'];
    final rawQuality = json['data_quality'] as Map<String, dynamic>?;
    final rawSource = json['source'] as Map<String, dynamic>?;
    final rawScores = json['scores'] as Map<String, dynamic>?;
    final rawNutrition = json['nutrition'];
    final rawAi = json['ai'] as Map<String, dynamic>?;
    final rawCreatedIso = json['created_at_utc'] as String?;
    final savedCreatedTr = json['created_at_tr'] as String?;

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
      categoryTag: json['category_tag'] as String?,
      productGroupKey: json['product_group_key'] as String?,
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
        lastUpdatedTr:
            (rawSource?['last_updated_tr'] as String?) ??
            _formatIsoDate(rawSource?['last_modified'] as String?),
      ),
      hasCrossContaminationInfo:
          json['has_cross_contamination_info'] as bool? ?? false,
      traceNoticeTr: json['trace_notice_tr'] as String?,
      nutrition: primaryNutrition,
      nutriScoreGrade: rawScores?['nutriscore_grade'] as String?,
      novaGroup: (rawScores?['nova_group'] as num?)?.toInt(),
      createdAtIso: rawCreatedIso,
      createdAtTr: rawCreatedIso != null && rawCreatedIso.isNotEmpty
          ? _formatCreatedTime(rawCreatedIso)
          : (savedCreatedTr ?? 'Az önce'),
      disclaimerTr:
          json['disclaimer_tr'] as String? ??
          'Bu değerlendirme ürün etiketi verisine dayanır, tıbbi tavsiye değildir.',
      rulesVersion: json['rules_version'] as String?,
      aiInfo: rawAi != null ? AiAnalysisInfo.fromJson(rawAi) : null,
    );
  }
}

AnalysisStatus _statusFromApi(String? raw) => switch (raw) {
  'CONFLICT' => AnalysisStatus.conflict,
  'TRACE_WARNING' => AnalysisStatus.traceWarning,
  'NO_CONFLICT_FOUND' => AnalysisStatus.noConflictFound,
  _ => AnalysisStatus.uncertain,
};

String _statusToApi(AnalysisStatus status) => switch (status) {
  AnalysisStatus.conflict => 'CONFLICT',
  AnalysisStatus.traceWarning => 'TRACE_WARNING',
  AnalysisStatus.noConflictFound => 'NO_CONFLICT_FOUND',
  AnalysisStatus.uncertain => 'UNCERTAIN',
};

AnalysisInputType _inputTypeFromApi(String? raw) => switch (raw) {
  'barcode' => AnalysisInputType.barcode,
  'label_photo' => AnalysisInputType.labelPhoto,
  _ => AnalysisInputType.manual,
};

String _inputTypeToApi(AnalysisInputType type) => switch (type) {
  AnalysisInputType.barcode => 'barcode',
  AnalysisInputType.labelPhoto => 'label_photo',
  AnalysisInputType.manual => 'manual',
};

DataQualityLevel _qualityFromApi(String? raw) => switch (raw) {
  'sufficient' => DataQualityLevel.sufficient,
  'partial' => DataQualityLevel.partial,
  _ => DataQualityLevel.insufficient,
};

String _qualityToApi(DataQualityLevel level) => switch (level) {
  DataQualityLevel.sufficient => 'sufficient',
  DataQualityLevel.partial => 'partial',
  DataQualityLevel.insufficient => 'insufficient',
};

String _basisToApi(NutritionBasis basis) => switch (basis) {
  NutritionBasis.per100ml => 'per_100ml',
  NutritionBasis.perServing => 'per_serving',
  NutritionBasis.per100g => 'per_100g',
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
  final now = DateTime.now();
  final today = DateTime(now.year, now.month, now.day);
  final target = DateTime(parsed.year, parsed.month, parsed.day);
  final diffDays = today.difference(target).inDays;

  final hour = parsed.hour.toString().padLeft(2, '0');
  final minute = parsed.minute.toString().padLeft(2, '0');
  if (diffDays == 0) {
    return 'Bugün · $hour:$minute';
  }
  if (diffDays == 1) {
    return 'Dün · $hour:$minute';
  }
  final day = parsed.day.toString().padLeft(2, '0');
  final month = parsed.month.toString().padLeft(2, '0');
  return '$day.$month.${parsed.year} · $hour:$minute';
}
