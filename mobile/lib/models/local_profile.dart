import 'user_restriction.dart';

/// Kullanıcının yalnızca kendi cihazında yerel olarak saklanan profili.
class LocalProfile {
  const LocalProfile({
    required this.displayName,
    required this.avatarId,
    required this.onboardingCompleted,
    required this.privacyAcknowledged,
    required this.restrictions,
    this.customPhotoBase64,
  });

  final String displayName;
  final String avatarId;
  final String? customPhotoBase64;
  final bool onboardingCompleted;
  final bool privacyAcknowledged;
  final List<UserRestriction> restrictions;

  factory LocalProfile.empty() => const LocalProfile(
    displayName: '',
    avatarId: 'leaf',
    customPhotoBase64: null,
    onboardingCompleted: false,
    privacyAcknowledged: false,
    restrictions: <UserRestriction>[],
  );

  LocalProfile copyWith({
    String? displayName,
    String? avatarId,
    String? customPhotoBase64,
    bool clearCustomPhoto = false,
    bool? onboardingCompleted,
    bool? privacyAcknowledged,
    List<UserRestriction>? restrictions,
  }) {
    return LocalProfile(
      displayName: displayName ?? this.displayName,
      avatarId: avatarId ?? this.avatarId,
      customPhotoBase64: clearCustomPhoto
          ? null
          : (customPhotoBase64 ?? this.customPhotoBase64),
      onboardingCompleted: onboardingCompleted ?? this.onboardingCompleted,
      privacyAcknowledged: privacyAcknowledged ?? this.privacyAcknowledged,
      restrictions: restrictions ?? this.restrictions,
    );
  }

  Map<String, dynamic> toJson() => {
    'display_name': displayName,
    'avatar_id': avatarId,
    if (customPhotoBase64 != null) 'custom_photo_base64': customPhotoBase64,
    'onboarding_completed': onboardingCompleted,
    'privacy_acknowledged': privacyAcknowledged,
    'restrictions': [
      for (final r in restrictions)
        {
          'id': r.id,
          'restriction_code': r.restrictionCode,
          'custom_term': r.customTerm,
          'display_name': r.displayName,
          'kind': restrictionKindToApi(r.kind),
          'warn_traces': r.warnTraces,
        },
    ],
  };

  factory LocalProfile.fromJson(Map<String, dynamic> json) {
    final rawList = json['restrictions'];
    final rawPhoto = json['custom_photo_base64'] as String?;
    return LocalProfile(
      displayName: json['display_name'] as String? ?? '',
      avatarId: json['avatar_id'] as String? ?? 'leaf',
      customPhotoBase64:
          (rawPhoto != null && rawPhoto.isNotEmpty) ? rawPhoto : null,
      onboardingCompleted: json['onboarding_completed'] as bool? ?? false,
      privacyAcknowledged: json['privacy_acknowledged'] as bool? ?? false,
      restrictions: rawList is List
          ? rawList
              .whereType<Map<String, dynamic>>()
              .map(UserRestriction.fromJson)
              .toList()
          : const <UserRestriction>[],
    );
  }
}
