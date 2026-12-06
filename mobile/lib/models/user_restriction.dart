import 'enums.dart';

/// Kısıtlama kataloğundaki standart bir öğeyi temsil eder.
/// Aşama 4'te backend'deki `restrictions` tablosundan gelecek.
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
}
