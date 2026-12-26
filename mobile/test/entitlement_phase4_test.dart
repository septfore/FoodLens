import 'dart:convert';

import 'package:flutter_test/flutter_test.dart';
import 'package:http/http.dart' as http;
import 'package:http/testing.dart';

import 'package:foodwise/core/api_client.dart';
import 'package:foodwise/core/api_exception.dart';
import 'package:foodwise/features/subscription/entitlement_view_model.dart';
import 'package:foodwise/models/entitlement_status.dart';
import 'package:foodwise/repositories/entitlement_repository.dart';
import 'package:foodwise/services/auth_session_service.dart';
import 'package:foodwise/services/billing_service.dart';

http.Response _json(Object body, int status) => http.Response.bytes(
  utf8.encode(jsonEncode(body)),
  status,
  headers: {'content-type': 'application/json'},
);

class _FakeAppleAdapter implements AppleSignInAdapter {
  @override
  bool get isSupportedOnCurrentPlatform => true;

  @override
  Future<AppleCredentialPayload> requestCredential() async {
    return const AppleCredentialPayload(
      identityToken: 'fake.apple.id.token',
      rawNonce: 'nonce-123',
      email: 'user@privaterelay.appleid.com',
    );
  }
}

class _FakeBillingService implements BillingService {
  bool purchaseSucceeds = true;
  bool restoreSucceeds = true;
  String? loggedInUser;

  @override
  bool get isStoreSupportedOnCurrentPlatform => true;

  @override
  Future<List<SubscriptionPlanOption>> loadOfferings() async =>
      SubscriptionPlanOption.defaultPlans;

  @override
  Future<void> logInUser(String userId) async {
    loggedInUser = userId;
  }

  @override
  Future<void> logOutUser() async {
    loggedInUser = null;
  }

  @override
  Future<StorePurchaseOutcome> purchase(SubscriptionPlanOption plan) async {
    return StorePurchaseOutcome(
      success: purchaseSucceeds,
      cancelled: false,
      productId: plan.productId,
      messageTr: purchaseSucceeds ? 'Satın alındı' : 'Hata',
    );
  }

  @override
  Future<StorePurchaseOutcome> restoreStorePurchases() async {
    return StorePurchaseOutcome(
      success: restoreSucceeds,
      cancelled: false,
      messageTr: restoreSucceeds ? 'Geri yüklendi' : 'Hata',
    );
  }
}

void main() {
  group('Faz 4: Kota, Apple ile Giriş, Abonelik ve Hesap Silme testleri', () {
    test('ApiClient HTTP 402 yanıtını quotaExceeded ve X-Guest-Id başlığıyla işler', () async {
      String? seenGuestId;
      String? seenAuth;

      final client = ApiClient(
        baseUrl: 'https://foodwise.example.com',
        getAuthToken: () async => 'jwt_abc',
        getGuestId: () async => 'fw_guest_12345',
        httpClient: MockClient((request) async {
          seenGuestId = request.headers['X-Guest-Id'];
          seenAuth = request.headers['Authorization'];
          return _json({
            'error': {
              'code': 'WEEKLY_QUOTA_EXCEEDED',
              'message': 'Haftalık 3 akıllı işlem hakkınız doldu.',
              'suggested_action': 'OPEN_PAYWALL',
            },
          }, 402);
        }),
      );

      await expectLater(
        () => client.postJson('/v1/compare', body: const {}),
        throwsA(
          isA<ApiException>()
              .having((e) => e.type, 'type', ApiErrorType.quotaExceeded)
              .having((e) => e.isQuotaExceeded, 'isQuotaExceeded', isTrue)
              .having((e) => e.suggestedAction, 'suggestedAction', 'OPEN_PAYWALL'),
        ),
      );
      expect(seenGuestId, 'fw_guest_12345');
      expect(seenAuth, 'Bearer jwt_abc');
    });

    test('AuthSessionService Apple ID token takası ile oturum açar ve saklar', () async {
      final storage = InMemoryAuthSessionStorage();
      final auth = AuthSessionService(
        storage: storage,
        appleAdapter: _FakeAppleAdapter(),
        supabaseUrl: 'https://demo.supabase.co',
        supabasePublishableKey: 'sb_publishable_demo',
        httpClient: MockClient((request) async {
          expect(request.url.path, '/auth/v1/token');
          expect(request.url.queryParameters['grant_type'], 'id_token');
          return _json({
            'access_token': 'supa_access_123',
            'refresh_token': 'supa_refresh_456',
            'expires_in': 3600,
            'user': {
              'id': '11111111-2222-3333-4444-555555555555',
              'email': 'user@privaterelay.appleid.com',
              'app_metadata': {'provider': 'apple'},
            },
          }, 200);
        }),
      );

      final session = await auth.signInWithApple();
      expect(session.userId, '11111111-2222-3333-4444-555555555555');
      expect(session.accessToken, 'supa_access_123');
      expect(auth.isSignedIn, isTrue);

      final persisted = await storage.readSession();
      expect(persisted?.accessToken, 'supa_access_123');
      expect(await auth.getValidAccessToken(), 'supa_access_123');
    });

    test('EntitlementViewModel restore ve kalıcı hesap silme akışlarını tamamlar', () async {
      var isProOnServer = true;
      var accountDeletedOnServer = false;

      final storage = InMemoryAuthSessionStorage(
        initialGuestId: 'fw_guest_999',
        initialSession: const AuthSession(
          userId: '11111111-2222-3333-4444-555555555555',
          accessToken: 'jwt_valid',
          email: 'user@privaterelay.appleid.com',
          provider: 'apple',
        ),
      );
      final auth = AuthSessionService(storage: storage);
      final billing = _FakeBillingService();
      final api = ApiClient(
        baseUrl: 'https://foodwise.example.com',
        getAuthToken: auth.getValidAccessToken,
        getGuestId: auth.getOrCreateGuestId,
        httpClient: MockClient((request) async {
          if (request.method == 'GET' && request.url.path == '/v1/me/entitlement') {
            return _json({
              'plan': isProOnServer ? 'pro' : 'free',
              'is_pro': isProOnServer,
              'is_authenticated': true,
              'user_id': '11111111-2222-3333-4444-555555555555',
              'subscription_status': isProOnServer ? 'active' : 'none',
              'will_renew': isProOnServer,
              'quota': {
                'week_key': '2026-W52',
                'enforcement_enabled': true,
                'is_unlimited': isProOnServer,
                'weekly_limit': 3,
                'used_this_week': 1,
                'remaining_this_week': 2,
                'vision_ocr_used': 1,
                'compare_used': 0,
                'resets_at_utc': '2026-12-28T00:00:00Z',
              },
              'privacy_url': 'https://septfore.github.io/FoodLens/legal/privacy.html',
              'terms_url': 'https://septfore.github.io/FoodLens/legal/terms.html',
              'privacy_note_tr': 'Alerjiler cihazda kalır.',
            }, 200);
          }
          if (request.method == 'POST' && request.url.path == '/v1/me/restore') {
            return _json({
              'restored': true,
              'source': 'revenuecat_api',
              'message_tr': 'FoodWise Pro aboneliğiniz geri yüklendi.',
              'entitlement': {
                'plan': 'pro',
                'is_pro': true,
                'is_authenticated': true,
                'user_id': '11111111-2222-3333-4444-555555555555',
                'subscription_status': 'active',
                'will_renew': true,
                'quota': {
                  'week_key': '2026-W52',
                  'enforcement_enabled': true,
                  'is_unlimited': true,
                  'weekly_limit': 3,
                  'used_this_week': 1,
                  'remaining_this_week': 3,
                  'vision_ocr_used': 1,
                  'compare_used': 0,
                  'resets_at_utc': '2026-12-28T00:00:00Z',
                },
                'privacy_url': 'https://septfore.github.io/FoodLens/legal/privacy.html',
                'terms_url': 'https://septfore.github.io/FoodLens/legal/terms.html',
                'privacy_note_tr': 'Alerjiler cihazda kalır.',
              },
            }, 200);
          }
          if (request.method == 'DELETE' && request.url.path == '/v1/me/account') {
            accountDeletedOnServer = true;
            isProOnServer = false;
            return _json({
              'deleted': true,
              'user_id': '11111111-2222-3333-4444-555555555555',
              'auth_user_deleted': true,
              'entitlement_data_deleted': true,
              'message_tr': 'Hesabınız kalıcı olarak silindi.',
            }, 200);
          }
          return _json({'error': {'code': 'NOT_FOUND', 'message': 'Yok'}}, 404);
        }),
      );

      final vm = EntitlementViewModel(
        repository: EntitlementRepository(api),
        authService: auth,
        billingService: billing,
      );

      await vm.initialize();
      expect(vm.isPro, isTrue);
      expect(vm.shortBadgeLabel, 'Pro');
      expect(billing.loggedInUser, '11111111-2222-3333-4444-555555555555');

      final restored = await vm.restorePurchases();
      expect(restored, isTrue);
      expect(vm.isPro, isTrue);

      final deleted = await vm.deleteAccount();
      expect(deleted, isTrue);
      expect(accountDeletedOnServer, isTrue);
      expect(vm.isSignedIn, isFalse);
      expect(vm.isPro, isFalse);
      expect(billing.loggedInUser, isNull);
    });
  });
}
