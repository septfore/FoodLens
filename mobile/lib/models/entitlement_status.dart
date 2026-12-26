/// Faz 4: Haftalık akıllı kullanım kotası, abonelik durumu ve oturum modelleri.
///
/// Gizlilik koruyan hibrit model gereği bu modellerde kişisel sağlık/alerji
/// verisi bulunmaz; yalnızca abonelik planı, oturum kimliği ve haftalık sayaç
/// bilgisi taşınır.
class WeeklyQuota {
  const WeeklyQuota({
    required this.weekKey,
    required this.enforcementEnabled,
    required this.isUnlimited,
    required this.weeklyLimit,
    required this.usedThisWeek,
    required this.remainingThisWeek,
    required this.visionOcrUsed,
    required this.compareUsed,
    required this.resetsAtUtc,
  });

  factory WeeklyQuota.fromJson(Map<String, dynamic> json) {
    return WeeklyQuota(
      weekKey: (json['week_key'] as String?) ?? '',
      enforcementEnabled: (json['enforcement_enabled'] as bool?) ?? true,
      isUnlimited: (json['is_unlimited'] as bool?) ?? false,
      weeklyLimit: (json['weekly_limit'] as num?)?.toInt() ?? 3,
      usedThisWeek: (json['used_this_week'] as num?)?.toInt() ?? 0,
      remainingThisWeek: (json['remaining_this_week'] as num?)?.toInt() ?? 3,
      visionOcrUsed: (json['vision_ocr_used'] as num?)?.toInt() ?? 0,
      compareUsed: (json['compare_used'] as num?)?.toInt() ?? 0,
      resetsAtUtc: (json['resets_at_utc'] as String?) ?? '',
    );
  }

  factory WeeklyQuota.defaultFree() => const WeeklyQuota(
    weekKey: '',
    enforcementEnabled: true,
    isUnlimited: false,
    weeklyLimit: 3,
    usedThisWeek: 0,
    remainingThisWeek: 3,
    visionOcrUsed: 0,
    compareUsed: 0,
    resetsAtUtc: '',
  );

  final String weekKey;
  final bool enforcementEnabled;
  final bool isUnlimited;
  final int weeklyLimit;
  final int usedThisWeek;
  final int remainingThisWeek;
  final int visionOcrUsed;
  final int compareUsed;
  final String resetsAtUtc;

  bool get isExhausted =>
      enforcementEnabled && !isUnlimited && remainingThisWeek <= 0;
}

class EntitlementStatus {
  const EntitlementStatus({
    required this.plan,
    required this.isPro,
    required this.isAuthenticated,
    this.userId,
    required this.subscriptionStatus,
    this.productId,
    this.store,
    required this.willRenew,
    this.expiresAtUtc,
    required this.quota,
    required this.privacyUrl,
    required this.termsUrl,
    required this.privacyNoteTr,
  });

  factory EntitlementStatus.fromJson(Map<String, dynamic> json) {
    final quotaMap = json['quota'];
    return EntitlementStatus(
      plan: (json['plan'] as String?) ?? 'free',
      isPro: (json['is_pro'] as bool?) ?? false,
      isAuthenticated: (json['is_authenticated'] as bool?) ?? false,
      userId: json['user_id'] as String?,
      subscriptionStatus: (json['subscription_status'] as String?) ?? 'none',
      productId: json['product_id'] as String?,
      store: json['store'] as String?,
      willRenew: (json['will_renew'] as bool?) ?? false,
      expiresAtUtc: json['expires_at_utc'] as String?,
      quota: quotaMap is Map<String, dynamic>
          ? WeeklyQuota.fromJson(quotaMap)
          : WeeklyQuota.defaultFree(),
      privacyUrl:
          (json['privacy_url'] as String?) ??
          'https://septfore.github.io/FoodLens/legal/privacy.html',
      termsUrl:
          (json['terms_url'] as String?) ??
          'https://septfore.github.io/FoodLens/legal/terms.html',
      privacyNoteTr:
          (json['privacy_note_tr'] as String?) ??
          'Alerjileriniz, hastalıklarınız ve profiliniz yalnızca cihazınızda saklanır.',
    );
  }

  factory EntitlementStatus.initialFree({
    required String privacyUrl,
    required String termsUrl,
  }) => EntitlementStatus(
    plan: 'free',
    isPro: false,
    isAuthenticated: false,
    subscriptionStatus: 'none',
    willRenew: false,
    quota: WeeklyQuota.defaultFree(),
    privacyUrl: privacyUrl,
    termsUrl: termsUrl,
    privacyNoteTr:
        'Alerjileriniz, hastalıklarınız ve profiliniz yalnızca cihazınızda saklanır; '
        'sunucuda yalnızca abonelik planı ve haftalık kullanım sayacı tutulur.',
  );

  final String plan;
  final bool isPro;
  final bool isAuthenticated;
  final String? userId;
  final String subscriptionStatus;
  final String? productId;
  final String? store;
  final bool willRenew;
  final String? expiresAtUtc;
  final WeeklyQuota quota;
  final String privacyUrl;
  final String termsUrl;
  final String privacyNoteTr;
}

class RestorePurchaseResult {
  const RestorePurchaseResult({
    required this.restored,
    required this.source,
    required this.messageTr,
    required this.entitlement,
  });

  factory RestorePurchaseResult.fromJson(Map<String, dynamic> json) {
    return RestorePurchaseResult(
      restored: (json['restored'] as bool?) ?? false,
      source: (json['source'] as String?) ?? 'none',
      messageTr: (json['message_tr'] as String?) ?? '',
      entitlement: EntitlementStatus.fromJson(
        (json['entitlement'] as Map<String, dynamic>?) ??
            const <String, dynamic>{},
      ),
    );
  }

  final bool restored;
  final String source;
  final String messageTr;
  final EntitlementStatus entitlement;
}

class DeleteAccountResult {
  const DeleteAccountResult({
    required this.deleted,
    required this.userId,
    required this.authUserDeleted,
    required this.entitlementDataDeleted,
    required this.messageTr,
  });

  factory DeleteAccountResult.fromJson(Map<String, dynamic> json) {
    return DeleteAccountResult(
      deleted: (json['deleted'] as bool?) ?? false,
      userId: (json['user_id'] as String?) ?? '',
      authUserDeleted: (json['auth_user_deleted'] as bool?) ?? false,
      entitlementDataDeleted:
          (json['entitlement_data_deleted'] as bool?) ?? false,
      messageTr:
          (json['message_tr'] as String?) ??
          'Hesabınız kalıcı olarak silindi.',
    );
  }

  final bool deleted;
  final String userId;
  final bool authUserDeleted;
  final bool entitlementDataDeleted;
  final String messageTr;
}

class AuthSession {
  const AuthSession({
    required this.userId,
    required this.accessToken,
    this.refreshToken,
    this.email,
    this.provider,
    this.expiresAtUtc,
  });

  factory AuthSession.fromJson(Map<String, dynamic> json) {
    return AuthSession(
      userId: (json['user_id'] as String?) ?? '',
      accessToken: (json['access_token'] as String?) ?? '',
      refreshToken: json['refresh_token'] as String?,
      email: json['email'] as String?,
      provider: json['provider'] as String?,
      expiresAtUtc: json['expires_at_utc'] != null
          ? DateTime.tryParse(json['expires_at_utc'] as String)?.toUtc()
          : null,
    );
  }

  final String userId;
  final String accessToken;
  final String? refreshToken;
  final String? email;
  final String? provider;
  final DateTime? expiresAtUtc;

  bool get isValid => userId.isNotEmpty && accessToken.isNotEmpty;

  bool get isExpiredOrExpiringSoon {
    if (expiresAtUtc == null) return false;
    return DateTime.now().toUtc().isAfter(
      expiresAtUtc!.subtract(const Duration(seconds: 60)),
    );
  }

  Map<String, dynamic> toJson() => {
    'user_id': userId,
    'access_token': accessToken,
    'refresh_token': refreshToken,
    'email': email,
    'provider': provider,
    'expires_at_utc': expiresAtUtc?.toUtc().toIso8601String(),
  };
}

class SubscriptionPlanOption {
  const SubscriptionPlanOption({
    required this.productId,
    required this.titleTr,
    required this.priceLabel,
    required this.periodLabelTr,
    required this.renewalDetailTr,
    this.badgeTr,
    this.isStoreVerifiedPrice = false,
  });

  final String productId;
  final String titleTr;
  final String priceLabel;
  final String periodLabelTr;
  final String renewalDetailTr;
  final String? badgeTr;
  final bool isStoreVerifiedPrice;

  static const List<SubscriptionPlanOption> defaultPlans = [
    SubscriptionPlanOption(
      productId: 'foodwise_pro_yearly',
      titleTr: 'Yıllık FoodLens Pro',
      priceLabel: '₺599,99 / yıl',
      periodLabelTr: 'Yıllık otomatik yenilenen abonelik (~₺50,00 / ay)',
      renewalDetailTr:
          'Dönem bitiminden en az 24 saat önce iptal edilmezse her yıl otomatik yenilenir.',
      badgeTr: 'En Avantajlı',
    ),
    SubscriptionPlanOption(
      productId: 'foodwise_pro_monthly',
      titleTr: 'Aylık FoodLens Pro',
      priceLabel: '₺79,99 / ay',
      periodLabelTr: 'Aylık otomatik yenilenen abonelik',
      renewalDetailTr:
          'Dönem bitiminden en az 24 saat önce iptal edilmezse her ay otomatik yenilenir.',
    ),
  ];
}
