import 'package:flutter/foundation.dart';
import 'package:flutter/services.dart';

import '../models/entitlement_status.dart';

class StorePurchaseOutcome {
  const StorePurchaseOutcome({
    required this.success,
    required this.cancelled,
    required this.messageTr,
    this.productId,
  });

  final bool success;
  final bool cancelled;
  final String messageTr;
  final String? productId;
}

/// RevenueCat / StoreKit 2 uygulama içi satın alma soyutlaması (Faz 4).
abstract class BillingService {
  bool get isStoreSupportedOnCurrentPlatform;
  Future<List<SubscriptionPlanOption>> loadOfferings();
  Future<void> logInUser(String userId);
  Future<void> logOutUser();
  Future<StorePurchaseOutcome> purchase(SubscriptionPlanOption plan);
  Future<StorePurchaseOutcome> restoreStorePurchases();
}

/// RevenueCat (`purchases_flutter`) / StoreKit 2 entegrasyonuna hazır
/// MethodChannel tabanlı faturalandırma servisi.
///
/// iOS platformu Faz 5'te oluşturulduğunda doğrudan `purchases_flutter` veya
/// native StoreKit 2 köprüsüne bağlanır; Android/masaüstü yerel testlerinde
/// uygulamayı çökertmeden anlaşılır rehberlik sunar.
class RevenueCatChannelBillingService implements BillingService {
  RevenueCatChannelBillingService({MethodChannel? channel})
    : _channel = channel ?? const MethodChannel('com.foodwise/revenuecat');

  final MethodChannel _channel;

  @override
  bool get isStoreSupportedOnCurrentPlatform =>
      !kIsWeb &&
      (defaultTargetPlatform == TargetPlatform.iOS ||
          defaultTargetPlatform == TargetPlatform.android);

  @override
  Future<List<SubscriptionPlanOption>> loadOfferings() async {
    if (!isStoreSupportedOnCurrentPlatform) {
      return SubscriptionPlanOption.defaultPlans;
    }
    try {
      final raw = await _channel.invokeListMethod<dynamic>('getOfferings');
      if (raw == null || raw.isEmpty) {
        return SubscriptionPlanOption.defaultPlans;
      }
      final parsed = <SubscriptionPlanOption>[];
      for (final item in raw) {
        if (item is Map) {
          final id = (item['productId'] as String?)?.trim() ?? '';
          final title = (item['title'] as String?)?.trim() ?? '';
          final price = (item['priceLabel'] as String?)?.trim() ?? '';
          if (id.isNotEmpty && price.isNotEmpty) {
            parsed.add(
              SubscriptionPlanOption(
                productId: id,
                titleTr: title.isNotEmpty ? title : id,
                priceLabel: price,
                periodLabelTr:
                    (item['periodLabelTr'] as String?) ??
                    'Otomatik yenilenen abonelik',
                renewalDetailTr:
                    (item['renewalDetailTr'] as String?) ??
                    'Dönem bitiminden en az 24 saat önce iptal edilmezse otomatik yenilenir.',
                badgeTr: item['badgeTr'] as String?,
                isStoreVerifiedPrice: true,
              ),
            );
          }
        }
      }
      return parsed.isNotEmpty ? parsed : SubscriptionPlanOption.defaultPlans;
    } on MissingPluginException {
      return SubscriptionPlanOption.defaultPlans;
    } on PlatformException {
      return SubscriptionPlanOption.defaultPlans;
    }
  }

  @override
  Future<void> logInUser(String userId) async {
    if (!isStoreSupportedOnCurrentPlatform || userId.trim().isEmpty) return;
    try {
      await _channel.invokeMethod<void>('logIn', {'appUserId': userId});
    } on MissingPluginException {
      // Yerel geliştirmede / Faz 5 öncesi güvenli yoksayma
    } on PlatformException {
      // Sessiz devam; sunucu senkronizasyonu yine çalışır
    }
  }

  @override
  Future<void> logOutUser() async {
    if (!isStoreSupportedOnCurrentPlatform) return;
    try {
      await _channel.invokeMethod<void>('logOut');
    } on MissingPluginException {
      // Güvenli yoksayma
    } on PlatformException {
      // Güvenli yoksayma
    }
  }

  @override
  Future<StorePurchaseOutcome> purchase(SubscriptionPlanOption plan) async {
    if (!isStoreSupportedOnCurrentPlatform) {
      return const StorePurchaseOutcome(
        success: false,
        cancelled: false,
        messageTr:
            'Uygulama içi satın alma yalnızca App Store / Google Play '
            'mağaza derlemelerinde kullanılabilir.',
      );
    }
    try {
      final result = await _channel.invokeMapMethod<String, dynamic>(
        'purchaseProduct',
        {'productId': plan.productId},
      );
      final purchased = (result?['purchased'] as bool?) ?? false;
      final cancelled = (result?['cancelled'] as bool?) ?? false;
      return StorePurchaseOutcome(
        success: purchased,
        cancelled: cancelled,
        productId: plan.productId,
        messageTr: purchased
            ? 'Satın alma onaylandı; FoodLens Pro etkinleştiriliyor...'
            : (cancelled
                  ? 'Satın alma işlemi iptal edildi.'
                  : ((result?['message'] as String?) ??
                        'Satın alma tamamlanamadı.')),
      );
    } on MissingPluginException {
      return const StorePurchaseOutcome(
        success: false,
        cancelled: false,
        messageTr:
            'RevenueCat / StoreKit 2 mağaza paketi bu yerel derlemede bağlı '
            'değil (Faz 5 iOS / TestFlight kurulumu ile aktif olur).',
      );
    } on PlatformException catch (e) {
      return StorePurchaseOutcome(
        success: false,
        cancelled: e.code == 'PURCHASE_CANCELLED',
        messageTr: e.message ?? 'Satın alma sırasında mağaza hatası oluştu.',
      );
    }
  }

  @override
  Future<StorePurchaseOutcome> restoreStorePurchases() async {
    if (!isStoreSupportedOnCurrentPlatform) {
      return const StorePurchaseOutcome(
        success: true,
        cancelled: false,
        messageTr: 'Sunucu abonelik kaydı kontrol ediliyor...',
      );
    }
    try {
      final result = await _channel.invokeMapMethod<String, dynamic>(
        'restorePurchases',
      );
      final restored = (result?['restored'] as bool?) ?? false;
      return StorePurchaseOutcome(
        success: restored,
        cancelled: false,
        messageTr: restored
            ? 'Mağaza satın alımları geri yüklendi; sunucu ile eşitleniyor...'
            : 'Mağazada aktif satın alma bulunamadı; sunucu kaydı kontrol ediliyor...',
      );
    } on MissingPluginException {
      return const StorePurchaseOutcome(
        success: true,
        cancelled: false,
        messageTr: 'Sunucu abonelik kaydı kontrol ediliyor...',
      );
    } on PlatformException catch (e) {
      return StorePurchaseOutcome(
        success: false,
        cancelled: false,
        messageTr: e.message ?? 'Satın alımlar geri yüklenirken hata oluştu.',
      );
    }
  }
}
