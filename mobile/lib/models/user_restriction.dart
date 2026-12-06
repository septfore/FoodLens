import 'enums.dart';

/// Kısıtlama kataloğundaki standart bir öğeyi temsil eder (`GET /v1/restrictions`).
class RestrictionOption {
  const RestrictionOption({
    required this.code,
    required this.nameTr,
    required this.defaultKind,
    this.isMajorAllergen = false,
  });

  final String code;
  final String nameTr;
  final RestrictionKind defaultKind;
  final bool isMajorAllergen;

  factory RestrictionOption.fromJson(Map<String, dynamic> json) {
    return RestrictionOption(
      code: json['code'] as String? ?? '',
      nameTr: json['name_tr'] as String? ?? '',
      defaultKind: restrictionKindFromApi(json['default_kind'] as String?),
      isMajorAllergen: json['is_major_allergen'] as bool? ?? false,
    );
  }
}

/// Kullanıcının profiline eklediği tek bir beslenme kısıtlaması.
class UserRestriction {
  const UserRestriction({
    required this.id,
    this.restrictionCode,
    this.customTerm,
    required this.displayName,
    required this.kind,
    required this.warnTraces,
  });

  final String id;
  final String? restrictionCode;
  final String? customTerm;
  final String displayName;
  final RestrictionKind kind;
  final bool warnTraces;

  bool get isCustom => restrictionCode == null && customTerm != null;

  UserRestriction copyWith({
    RestrictionKind? kind,
    bool? warnTraces,
  }) {
    return UserRestriction(
      id: id,
      restrictionCode: restrictionCode,
      customTerm: customTerm,
      displayName: displayName,
      kind: kind ?? this.kind,
      warnTraces: warnTraces ?? this.warnTraces,
    );
  }

  factory UserRestriction.fromJson(Map<String, dynamic> json) {
    return UserRestriction(
      id: json['id'] as String? ?? '',
      restrictionCode: json['restriction_code'] as String?,
      customTerm: json['custom_term'] as String?,
      displayName: json['display_name'] as String? ?? 'Kısıtlama',
      kind: restrictionKindFromApi(json['kind'] as String?),
      warnTraces: json['warn_traces'] as bool? ?? false,
    );
  }

  /// Backend `PUT /v1/me/restrictions` isteği için JSON gövdesi.
  Map<String, dynamic> toApiInputJson() => {
    if (restrictionCode != null) 'restriction_code': restrictionCode,
    if (customTerm != null) 'custom_term': customTerm,
    'kind': restrictionKindToApi(kind),
    'warn_traces': warnTraces,
  };
}

RestrictionKind restrictionKindFromApi(String? raw) => switch (raw) {
  'allergy' => RestrictionKind.allergy,
  'intolerance' => RestrictionKind.intolerance,
  'medical' => RestrictionKind.medical,
  _ => RestrictionKind.preference,
};

String restrictionKindToApi(RestrictionKind kind) => switch (kind) {
  RestrictionKind.allergy => 'allergy',
  RestrictionKind.intolerance => 'intolerance',
  RestrictionKind.medical => 'medical',
  RestrictionKind.preference => 'preference',
};
