import 'user_restriction.dart';

/// Backend `GET /v1/me/profile` yanıtını temsil eden kullanıcı profili modeli.
class UserProfile {
  const UserProfile({
    required this.userId,
    this.displayName,
    this.email,
    this.healthConsentAt,
    required this.hasHealthConsent,
    required this.restrictions,
  });

  final String userId;
  final String? displayName;
  final String? email;
  final String? healthConsentAt;
  final bool hasHealthConsent;
  final List<UserRestriction> restrictions;

  factory UserProfile.fromJson(Map<String, dynamic> json) {
    final rawList = json['restrictions'];
    return UserProfile(
      userId: json['user_id'] as String? ?? '',
      displayName: json['display_name'] as String?,
      email: json['email'] as String?,
      healthConsentAt: json['health_consent_at'] as String?,
      hasHealthConsent: json['has_health_consent'] as bool? ?? false,
      restrictions: rawList is List
          ? rawList
              .whereType<Map<String, dynamic>>()
              .map(UserRestriction.fromJson)
              .toList()
          : const <UserRestriction>[],
    );
  }
}
