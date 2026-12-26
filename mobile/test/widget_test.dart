import 'dart:convert';
import 'dart:io';
import 'dart:typed_data';

import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:http/http.dart' as http;
import 'package:http/testing.dart';

import 'package:foodwise/app.dart';
import 'package:foodwise/core/api_client.dart';
import 'package:foodwise/core/widgets/empty_view.dart';
import 'package:foodwise/core/widgets/error_view.dart';
import 'package:foodwise/data/mock_data.dart';
import 'package:foodwise/features/history/history_view_model.dart';
import 'package:foodwise/features/home/backend_status_view_model.dart';
import 'package:foodwise/features/profile/profile_view_model.dart';
import 'package:foodwise/models/analysis_result.dart';
import 'package:foodwise/models/enums.dart';
import 'package:foodwise/models/local_profile.dart';
import 'package:foodwise/repositories/analysis_repository.dart';
import 'package:foodwise/repositories/entitlement_repository.dart';
import 'package:foodwise/repositories/health_repository.dart';
import 'package:foodwise/repositories/ocr_repository.dart';
import 'package:foodwise/repositories/product_repository.dart';
import 'package:foodwise/services/auth_session_service.dart';
import 'package:foodwise/services/local_history_storage.dart';
import 'package:foodwise/services/local_profile_storage.dart';
import 'package:foodwise/services/ocr_service.dart';
import 'package:foodwise/services/ocr_text_cleaner.dart';

http.Response _jsonBytes(Object data, int statusCode) {
  return http.Response.bytes(
    utf8.encode(jsonEncode(data)),
    statusCode,
    headers: {'content-type': 'application/json'},
  );
}

LocalProfile _completedProfile() => LocalProfile(
  displayName: 'Eylül',
  avatarId: 'leaf',
  onboardingCompleted: true,
  privacyAcknowledged: true,
  restrictions: MockData.initialUserRestrictions(),
);

HealthRepository _okHealthRepository() {
  final mockClient = MockClient((_) async {
    return _jsonBytes({
      'status': 'ok',
      'service': 'foodwise-api',
      'version': '0.1.0',
      'environment': 'development',
      'timestamp_utc': '2026-12-06T12:00:00Z',
    }, 200);
  });
  return HealthRepository(
    ApiClient(baseUrl: 'http://10.0.2.2:8000', httpClient: mockClient),
  );
}

ProductRepository _mockProductRepository() {
  final mockClient = MockClient((request) async {
    if (request.url.path.endsWith('/3017620422003')) {
      return _jsonBytes({
        'barcode': '3017620422003',
        'name': 'Nutella',
        'brand': 'Ferrero',
        'quantity': {'value': 400, 'unit': 'g', 'raw': '400 g'},
        'ingredients_text': 'Şeker, bitkisel yağ, fındık (%13), kakao.',
        'ingredients_lang': 'tr',
        'declared_allergens': [
          {
            'code': 'nuts',
            'label_tr': 'Sert Kabuklu Yemişler',
            'type': 'contains',
            'source': 'off_tags',
          },
        ],
        'nutrition': [
          {
            'basis': 'per_100g',
            'energy_kcal': 539,
            'fat_g': 30.9,
            'sugars_g': 56.3,
            'protein_g': 6.3,
            'salt_g': 0.1,
          },
        ],
        'scores': {
          'nutriscore_grade': 'E',
          'nova_group': 4,
          'source': 'open_food_facts',
        },
        'data_quality': {
          'ingredients': 'sufficient',
          'nutrition': 'sufficient',
          'issues': <String>[],
        },
        'source': {
          'type': 'open_food_facts',
          'label_tr': 'Open Food Facts',
          'verification': 'unverified',
          'attribution': 'Veriler Open Food Facts katkıcılarına aittir (ODbL).',
        },
        'cached': false,
      }, 200);
    }
    if (request.url.path.endsWith('/8690000000009')) {
      return _jsonBytes({
        'barcode': '8690000000009',
        'name': 'İçeriksiz Test Ürünü',
        'ingredients_text': null,
        'declared_allergens': <dynamic>[],
        'nutrition': <dynamic>[],
        'data_quality': {
          'ingredients': 'insufficient',
          'nutrition': 'insufficient',
          'issues': ['İçerik listesi bulunmuyor.'],
        },
        'source': {
          'type': 'open_food_facts',
          'label_tr': 'Open Food Facts',
          'verification': 'unverified',
          'attribution': 'Veriler Open Food Facts katkıcılarına aittir (ODbL).',
        },
        'cached': false,
      }, 200);
    }
    return _jsonBytes({
      'error': {
        'code': 'PRODUCT_NOT_FOUND',
        'message': 'Ürün Open Food Facts veritabanında bulunamadı.',
        'suggested_action': 'SCAN_LABEL',
      },
    }, 404);
  });
  return ProductRepository(
    ApiClient(baseUrl: 'http://10.0.2.2:8000', httpClient: mockClient),
  );
}

AnalysisRepository _mockAnalysisRepository() {
  final mockClient = MockClient((request) async {
    final body = jsonDecode(request.body) as Map<String, dynamic>;
    final inputType = body['input_type'] as String? ?? 'manual';
    return _jsonBytes({
      'analysis_id': 'live-test-1',
      'product_name': body['product_name'] ?? 'Nutella',
      'brand': inputType == 'barcode' ? 'Ferrero' : null,
      'barcode': body['barcode'],
      'input_type': inputType,
      'overall_status': 'CONFLICT',
      'status_label_tr': 'Kısıtlamanızla çelişen içerik bulundu',
      'restriction_findings': [
        {
          'restriction_code': 'nuts',
          'restriction_name_tr': 'Sert Kabuklu Yemişler',
          'kind': 'allergy',
          'status': 'CONFLICT',
          'evidence': [
            {
              'matched_text': 'fındık (%13)',
              'source_label_tr': 'Etiket metni',
              'rule_label_tr': 'Kesin içerir',
            },
          ],
        },
      ],
      'ingredients': [
        {
          'raw_text': 'fındık (%13)',
          'canonical_key': 'hazelnut',
          'recognized': true,
          'function_category_tr': 'Sert kabuklu yemiş',
          'explanation_tr': 'Aroma ve doku veren sert kabuklu yemiş alerjeni.',
          'match_method': 'alias',
        },
      ],
      'unknown_ingredients': <String>[],
      'has_cross_contamination_info': false,
      'trace_notice_tr': null,
      'nutrition': <dynamic>[],
      'scores': null,
      'data_quality': {
        'ingredients': 'sufficient',
        'nutrition': 'insufficient',
        'issues': <String>[],
      },
      'source': {
        'type': 'user_label',
        'label_tr': 'Manuel Giriş',
        'verification': 'unverified',
      },
      'ai': {'status': 'skipped', 'reason': 'deterministic_rule_engine'},
      'rules_version': '2026.12.1',
      'created_at_utc': '2026-12-06T18:00:00Z',
      'disclaimer_tr':
          'Bu değerlendirme ürün etiketi verisine dayanır, tıbbi tavsiye değildir.',
    }, 200);
  });
  return AnalysisRepository(
    ApiClient(baseUrl: 'http://10.0.2.2:8000', httpClient: mockClient),
  );
}

/// 1×1 şeffaf PNG (widget testlerinde `Image.memory` önizlemesi için).
final Uint8List _samplePngBytes = base64Decode(
  'iVBORw0KGgoAAAANSUhEUgAAAAEAAAABCAQAAAC1HAwCAAAAC0lEQVR42mNkYAAAAAYAAjCB0C8AAAAASUVORK5CYII=',
);

class _FakeOcrService implements OcrService {
  _FakeOcrService({
    this.supported = true,
    this.rawTextToReturn,
    this.errorToThrow,
  });

  final bool supported;
  final String? rawTextToReturn;
  final OcrException? errorToThrow;
  OcrSource? lastSource;

  @override
  bool get isSupported => supported;

  @override
  Future<PickedLabelPhoto?> pickPhoto(OcrSource source) async {
    lastSource = source;
    if (errorToThrow != null) throw errorToThrow!;
    if (rawTextToReturn == null) return null;
    return PickedLabelPhoto(
      bytes: _samplePngBytes,
      source: source,
      mimeType: 'image/png',
    );
  }

  @override
  Future<OcrCaptureResult> recognizeBytes(
    Uint8List imageBytes, {
    required OcrSource source,
  }) async {
    lastSource = source;
    if (errorToThrow != null) throw errorToThrow!;
    return OcrCaptureResult(
      source: source,
      cleaned: OcrTextCleaner.clean(rawTextToReturn ?? ''),
      previewBytes: imageBytes,
    );
  }

  @override
  Future<OcrCaptureResult?> captureAndRecognize(OcrSource source) async {
    lastSource = source;
    if (errorToThrow != null) throw errorToThrow!;
    if (rawTextToReturn == null) return null;
    return OcrCaptureResult(
      source: source,
      cleaned: OcrTextCleaner.clean(rawTextToReturn!),
      previewBytes: _samplePngBytes,
    );
  }

  @override
  void dispose() {}
}

OcrRepository _unavailableOcrRepository() {
  final mockClient = MockClient((_) async {
    return _jsonBytes({
      'error': {
        'code': 'VISION_OCR_UNAVAILABLE',
        'message': 'Vision servisi test ortamında kapalı.',
      },
    }, 503);
  });
  return OcrRepository(
    ApiClient(baseUrl: 'http://10.0.2.2:8000', httpClient: mockClient),
  );
}

OcrRepository _mockVisionOcrRepository() {
  final mockClient = MockClient((_) async {
    return _jsonBytes({
      'engine': 'gemini_vision',
      'model': 'gemini-3.5-flash-lite',
      'cached': false,
      'product_name': 'Kakaolu Bisküvi',
      'brand': 'Test Marka',
      'ingredients_text': 'Buğday unu (%65), şeker, fındık (%8), kakao (%4).',
      'trace_statements': ['Eser miktarda süt içerebilir.'],
      'nutrition_per_100': {
        'basis': 'per_100g',
        'energy_kcal': 486,
        'fat_g': 21.0,
        'saturated_fat_g': 9.8,
        'carbohydrates_g': 67.0,
        'sugars_g': 31.0,
        'fiber_g': 2.8,
        'protein_g': 5.8,
        'salt_g': 0.65,
      },
      'quantity': {'value': 130, 'unit': 'g', 'raw': '130 g'},
      'macro_consistent': true,
      'confidence_notes_tr': <String>[],
    }, 200);
  });
  return OcrRepository(
    ApiClient(baseUrl: 'http://10.0.2.2:8000', httpClient: mockClient),
  );
}

EntitlementRepository _mockEntitlementRepository() {
  final mockClient = MockClient((_) async {
    return _jsonBytes({
      'plan': 'free',
      'is_pro': false,
      'is_authenticated': false,
      'user_id': null,
      'subscription_status': 'none',
      'product_id': null,
      'store': null,
      'will_renew': false,
      'expires_at_utc': null,
      'quota': {
        'week_key': '2026-W52',
        'enforcement_enabled': true,
        'is_unlimited': false,
        'weekly_limit': 3,
        'used_this_week': 0,
        'remaining_this_week': 3,
        'vision_ocr_used': 0,
        'compare_used': 0,
        'resets_at_utc': '2026-12-28T00:00:00Z',
      },
      'privacy_url': 'https://septfore.github.io/FoodLens/legal/privacy.html',
      'terms_url': 'https://septfore.github.io/FoodLens/legal/terms.html',
      'privacy_note_tr':
          'Alerjileriniz yalnızca cihazınızda saklanır.',
    }, 200);
  });
  return EntitlementRepository(
    ApiClient(baseUrl: 'http://10.0.2.2:8000', httpClient: mockClient),
  );
}

Finder _verticalScrollable({bool last = false}) {
  final finder = find.byWidgetPredicate(
    (w) => w is Scrollable && w.axisDirection == AxisDirection.down,
  );
  return last ? finder.last : finder.first;
}

Widget _buildTestApp({
  bool onboardingCompleted = true,
  LocalHistoryStorage? historyStorage,
  int historyPageSize = HistoryViewModel.defaultPageSize,
  HealthRepository? healthRepository,
  ProductRepository? productRepository,
  AnalysisRepository? analysisRepository,
  OcrRepository? ocrRepository,
  EntitlementRepository? entitlementRepository,
  AuthSessionService? authSessionService,
  OcrService? ocrService,
}) {
  return FoodWiseApp(
    profileStorage: InMemoryProfileStorage(
      initial: onboardingCompleted ? _completedProfile() : LocalProfile.empty(),
    ),
    historyStorage: historyStorage ?? InMemoryHistoryStorage(),
    historyPageSize: historyPageSize,
    healthRepository: healthRepository ?? _okHealthRepository(),
    productRepository: productRepository ?? _mockProductRepository(),
    analysisRepository: analysisRepository ?? _mockAnalysisRepository(),
    ocrRepository: ocrRepository ?? _unavailableOcrRepository(),
    entitlementRepository: entitlementRepository ?? _mockEntitlementRepository(),
    authSessionService:
        authSessionService ??
        AuthSessionService(
          storage: InMemoryAuthSessionStorage(initialGuestId: 'test_guest_001'),
        ),
    ocrService: ocrService ?? _FakeOcrService(),
  );
}

void main() {
  group('İlk kurulum (2 adımlı hesapsız profil) testleri', () {
    testWidgets(
      'İlk açılışta 2 adımlı profil kurulumu çalışır ve Ana Sayfaya geçer',
      (tester) async {
        await tester.pumpWidget(_buildTestApp(onboardingCompleted: false));
        await tester.pumpAndSettle();

        // Adım 1: Profil ismi, avatar ve alerjen seçimi
        expect(find.text('Profilini Oluştur (1/2)'), findsOneWidget);

        await tester.enterText(
          find.widgetWithText(TextField, 'Profil İsmin'),
          'Eylül',
        );

        final listScroll = find.byType(Scrollable).first;

        final peanutChip = find.text('Yer Fıstığı');
        await tester.scrollUntilVisible(
          peanutChip,
          200,
          scrollable: listScroll,
        );
        await tester.ensureVisible(peanutChip);
        await tester.pumpAndSettle();
        await tester.tap(peanutChip);
        await tester.pumpAndSettle();

        final nextBtn = find.text('Devam Et (1/2)');
        await tester.scrollUntilVisible(
          nextBtn,
          200,
          scrollable: listScroll,
        );
        await tester.ensureVisible(nextBtn);
        await tester.pumpAndSettle();
        await tester.tap(nextBtn);
        await tester.pumpAndSettle();

        // Adım 2: Çölyak / Laktoz İntoleransı ve gizlilik onayı
        expect(find.text('Hastalık ve Tercihler (2/2)'), findsOneWidget);

        await tester.tap(find.text('Çölyak (Glüten Kısıtlaması)'));
        await tester.pumpAndSettle();

        final step2Scroll = find.byType(Scrollable).first;
        final consentBox = find.byType(CheckboxListTile);
        await tester.scrollUntilVisible(
          consentBox,
          200,
          scrollable: step2Scroll,
        );
        await tester.ensureVisible(consentBox);
        await tester.pumpAndSettle();
        await tester.tap(consentBox);
        await tester.pumpAndSettle();

        final finishBtn = find.text('Profili Oluştur ve Başla');
        await tester.scrollUntilVisible(
          finishBtn,
          200,
          scrollable: step2Scroll,
        );
        await tester.ensureVisible(finishBtn);
        await tester.pumpAndSettle();
        await tester.tap(finishBtn);
        await tester.pumpAndSettle();

        // Doğrudan Ana Sayfa açılmalı ve isim + kısıtlamalar görünmeli
        expect(find.text('Merhaba, Eylül'), findsOneWidget);
        expect(find.text('Yer Fıstığı'), findsOneWidget);
        expect(find.text('Çölyak (Glüten Kısıtlaması)'), findsOneWidget);
      },
    );
  });

  group('FoodLens Midnight Health arayüz, tema ve navigasyon testleri', () {
    testWidgets(
      'Ana Sayfa sade FoodLens başlığını gösterir; backend, son analiz ve örnek kartları içermez',
      (tester) async {
        await tester.pumpWidget(_buildTestApp());
        await tester.pumpAndSettle();

        expect(find.text('FoodLens'), findsOneWidget);
        expect(find.text('Merhaba, Eylül'), findsOneWidget);
        expect(find.text('Barkod Tara'), findsOneWidget);
        expect(find.text('Backend bağlı'), findsNothing);
        expect(find.text('Son Analizleriniz'), findsNothing);
        expect(find.text('Örnek Analiz Sonuçları (4 Durum)'), findsNothing);

        final disclaimerFinder = find.textContaining(
          'Bu değerlendirme ürün etiketi verisine dayanır',
        );
        await tester.scrollUntilVisible(
          disclaimerFinder,
          200,
          scrollable: _verticalScrollable(),
        );
        expect(disclaimerFinder, findsOneWidget);
      },
    );

    test(
      'BackendStatusViewModel bağlantı hatasını yakalar ve yeniden denemede bağlanır',
      () async {
        var failFirst = true;
        final mockClient = MockClient((_) async {
          if (failFirst) {
            failFirst = false;
            throw const SocketException('Connection refused');
          }
          return _jsonBytes({
            'status': 'ok',
            'service': 'foodwise-api',
            'version': '0.1.0',
            'environment': 'development',
            'timestamp_utc': '2026-12-06T12:00:00Z',
          }, 200);
        });

        final repo = HealthRepository(
          ApiClient(baseUrl: 'http://10.0.2.2:8000', httpClient: mockClient),
        );
        final vm = BackendStatusViewModel(repo, checkImmediately: false);
        await vm.checkConnection();
        expect(vm.state, BackendConnectionState.error);

        await vm.checkConnection();
        expect(vm.state, BackendConnectionState.connected);
        expect(vm.health?.service, 'foodwise-api');
      },
    );

    testWidgets(
      'Ana sekmeler (Ana Sayfa, Geçmiş, Profil, Ayarlar) ve tema geçişi çalışır',
      (tester) async {
        await tester.pumpWidget(_buildTestApp());
        await tester.pumpAndSettle();

        await tester.tap(find.text('Geçmiş'));
        await tester.pumpAndSettle();
        expect(find.text('Analiz Geçmişi'), findsOneWidget);

        await tester.tap(find.text('Profil'));
        await tester.pumpAndSettle();
        expect(find.text('Beslenme Profilim'), findsOneWidget);
        expect(find.text('Yalnızca bu cihazda saklanır'), findsOneWidget);
        expect(find.text('Alerji'), findsOneWidget);

        await tester.scrollUntilVisible(
          find.text('Kişisel Tercih'),
          200,
          scrollable: _verticalScrollable(last: true),
        );
        expect(find.text('Kişisel Tercih'), findsOneWidget);

        await tester.tap(find.text('Ayarlar'));
        await tester.pumpAndSettle();
        expect(find.text('Tema Tercihi'), findsOneWidget);
        expect(find.text('Midnight'), findsOneWidget);
        await tester.tap(find.text('Aydınlık'));
        await tester.pumpAndSettle();
      },
    );

    testWidgets(
      'Çelişki bulunmayan üründe "Güvenli" denmez ve çapraz bulaşma notu görünür',
      (tester) async {
        await tester.pumpWidget(
          _buildTestApp(
            historyStorage: InMemoryHistoryStorage(
              initial: MockData.initialAnalyses(),
            ),
          ),
        );
        await tester.pumpAndSettle();

        await tester.tap(find.text('Geçmiş'));
        await tester.pumpAndSettle();

        await tester.scrollUntilVisible(
          find.text('Sade Pirinç Patlağı'),
          200,
          scrollable: _verticalScrollable(last: true),
        );
        await tester.tap(find.text('Sade Pirinç Patlağı'));
        await tester.pumpAndSettle();

        expect(
          find.text('Bilinen içeriklerde çelişki bulunamadı'),
          findsOneWidget,
        );
        expect(find.text('Güvenli'), findsNothing);
        final traceNotice = find.textContaining(
          'Etiket üzerinde çapraz bulaşma bilgisi bulunamadı',
        );
        await tester.scrollUntilVisible(
          traceNotice,
          200,
          scrollable: _verticalScrollable(last: true),
        );
        expect(traceNotice, findsOneWidget);
      },
    );

    testWidgets(
      'Çelişki içeren üründe kaynak ve veri yeterliliği rozetleri görünür',
      (tester) async {
        await tester.pumpWidget(
          _buildTestApp(
            historyStorage: InMemoryHistoryStorage(
              initial: MockData.initialAnalyses(),
            ),
          ),
        );
        await tester.pumpAndSettle();

        await tester.tap(find.text('Geçmiş'));
        await tester.pumpAndSettle();

        await tester.scrollUntilVisible(
          find.text('Kakaolu Bisküvi'),
          200,
          scrollable: _verticalScrollable(last: true),
        );
        await tester.tap(find.text('Kakaolu Bisküvi'));
        await tester.pumpAndSettle();

        expect(
          find.text('Kısıtlamanızla çelişen içerik bulundu'),
          findsOneWidget,
        );
        expect(
          find.textContaining('Kaynak: Open Food Facts'),
          findsOneWidget,
        );
        expect(find.text('İçerik: Veri yeterli'), findsOneWidget);
        expect(find.text('Besin: Veri kısmi'), findsOneWidget);
      },
    );

    testWidgets(
      'Belirsiz üründe tanınmayan içerikler açıkça gösterilir',
      (tester) async {
        await tester.pumpWidget(
          _buildTestApp(
            historyStorage: InMemoryHistoryStorage(
              initial: MockData.initialAnalyses(),
            ),
          ),
        );
        await tester.pumpAndSettle();

        await tester.tap(find.text('Geçmiş'));
        await tester.pumpAndSettle();

        await tester.scrollUntilVisible(
          find.text('Yulaflı Meyve Barı'),
          200,
          scrollable: _verticalScrollable(last: true),
        );
        await tester.tap(find.text('Yulaflı Meyve Barı'));
        await tester.pumpAndSettle();

        expect(find.text('Belirsiz — etiketi kontrol edin'), findsOneWidget);
        await tester.scrollUntilVisible(
          find.text('Tanınmayan veya Belirsiz İçerikler'),
          200,
          scrollable: _verticalScrollable(last: true),
        );
        expect(
          find.text('Tanınmayan veya Belirsiz İçerikler'),
          findsOneWidget,
        );
      },
    );

    testWidgets(
      'Etiket giriş ekranında boş metinde analiz butonu pasiftir, metin girilince onaylayıp analiz eder',
      (tester) async {
        await tester.pumpWidget(_buildTestApp());
        await tester.pumpAndSettle();

        await tester.scrollUntilVisible(
          find.text('İçerik Listesini Manuel Gir'),
          200,
          scrollable: _verticalScrollable(),
        );
        final manualCard = find.text('İçerik Listesini Manuel Gir');
        await tester.ensureVisible(manualCard);
        await tester.pumpAndSettle();
        await tester.tap(manualCard);
        await tester.pumpAndSettle();

        final buttonFinder = find.widgetWithText(
          FilledButton,
          'Metni Onayla ve Analiz Et (4 kısıtlama)',
        );
        await tester.scrollUntilVisible(
          buttonFinder,
          200,
          scrollable: _verticalScrollable(),
        );
        expect(tester.widget<FilledButton>(buttonFinder).onPressed, isNull);

        final ingredientsField = find.widgetWithText(
          TextField,
          'İçindekiler metni',
        );
        await tester.scrollUntilVisible(
          ingredientsField,
          -200,
          scrollable: _verticalScrollable(),
        );
        await tester.enterText(
          ingredientsField,
          'Pirinç unu, fındık (%13), tuz',
        );
        await tester.pump();

        await tester.scrollUntilVisible(
          buttonFinder,
          200,
          scrollable: _verticalScrollable(),
        );
        expect(tester.widget<FilledButton>(buttonFinder).onPressed, isNotNull);

        // Tek butonla metni onaylayıp canlı analizi çalıştır
        await tester.ensureVisible(buttonFinder);
        await tester.pumpAndSettle();
        await tester.tap(buttonFinder);
        await tester.pumpAndSettle();

        expect(find.text('Analiz Sonucu'), findsOneWidget);
        expect(
          find.text('Kısıtlamanızla çelişen içerik bulundu'),
          findsOneWidget,
        );
      },
    );

    testWidgets(
      'Barkod ekranı bilinen ürünü açar, kaynak ve veri yeterliliği gösterir',
      (tester) async {
        await tester.pumpWidget(_buildTestApp());
        await tester.pumpAndSettle();

        await tester.scrollUntilVisible(
          find.text('Barkod Tara'),
          200,
          scrollable: _verticalScrollable(),
        );
        await tester.tap(find.text('Barkod Tara'));
        await tester.pumpAndSettle();

        expect(find.text('Kamerayı Aç ve Barkod Tara'), findsOneWidget);

        final nutellaChip = find.text('3017620422003 (Nutella · 100g)');
        await tester.scrollUntilVisible(
          nutellaChip,
          200,
          scrollable: _verticalScrollable(),
        );
        await tester.ensureVisible(nutellaChip);
        await tester.pumpAndSettle();
        await tester.tap(nutellaChip);
        await tester.pumpAndSettle();

        expect(find.text('Ürün Bilgisi'), findsOneWidget);
        expect(find.text('Nutella'), findsOneWidget);
        expect(
          find.textContaining('Kaynak: Open Food Facts · Doğrulanmamış'),
          findsOneWidget,
        );

        // Ürün detayından doğrudan profil analizini çalıştır
        final analyzeBtn = find.text('Profilime Göre Analiz Et (4 kısıtlama)');
        await tester.scrollUntilVisible(
          analyzeBtn,
          200,
          scrollable: _verticalScrollable(),
        );
        await tester.ensureVisible(analyzeBtn);
        await tester.pumpAndSettle();
        await tester.tap(analyzeBtn);
        await tester.pumpAndSettle();

        expect(find.text('Analiz Sonucu'), findsOneWidget);
        expect(
          find.text('Kısıtlamanızla çelişen içerik bulundu'),
          findsOneWidget,
        );
      },
    );

    testWidgets(
      'Barkod bulunamadığında barkod korunarak etiket girişine gider',
      (tester) async {
        await tester.pumpWidget(_buildTestApp());
        await tester.pumpAndSettle();

        await tester.scrollUntilVisible(
          find.text('Barkod Tara'),
          200,
          scrollable: _verticalScrollable(),
        );
        await tester.tap(find.text('Barkod Tara'));
        await tester.pumpAndSettle();

        final notFoundChip = find.text('8699999999999 (Bulunamayan)');
        await tester.scrollUntilVisible(
          notFoundChip,
          200,
          scrollable: _verticalScrollable(),
        );
        await tester.ensureVisible(notFoundChip);
        await tester.pumpAndSettle();
        await tester.tap(notFoundChip);
        await tester.pumpAndSettle();

        final notFoundTitle = find.text('Ürün bulunamadı (8699999999999)');
        await tester.scrollUntilVisible(
          notFoundTitle,
          -200,
          scrollable: _verticalScrollable(),
        );
        expect(notFoundTitle, findsOneWidget);

        final enterLabelBtn = find.text('Bu Barkodla Etiket Gir');
        await tester.scrollUntilVisible(
          enterLabelBtn,
          200,
          scrollable: _verticalScrollable(),
        );
        await tester.ensureVisible(enterLabelBtn);
        await tester.pumpAndSettle();
        await tester.tap(enterLabelBtn);
        await tester.pumpAndSettle();

        expect(find.text('Barkod korundu: 8699999999999'), findsOneWidget);
      },
    );

    testWidgets(
      'İçeriksiz üründe açık uyarı ve etiket fotoğrafı yönlendirmesi görünür',
      (tester) async {
        await tester.pumpWidget(_buildTestApp());
        await tester.pumpAndSettle();

        await tester.scrollUntilVisible(
          find.text('Barkod Tara'),
          200,
          scrollable: _verticalScrollable(),
        );
        await tester.tap(find.text('Barkod Tara'));
        await tester.pumpAndSettle();

        final barcodeField = find.byType(TextField).first;
        await tester.scrollUntilVisible(
          barcodeField,
          200,
          scrollable: _verticalScrollable(),
        );
        await tester.enterText(barcodeField, '8690000000009');

        final searchBtn = find.text('Open Food Facts\'te Sorgula');
        await tester.scrollUntilVisible(
          searchBtn,
          200,
          scrollable: _verticalScrollable(),
        );
        await tester.ensureVisible(searchBtn);
        await tester.pumpAndSettle();
        await tester.tap(searchBtn);
        await tester.pumpAndSettle();

        expect(find.text('İçeriksiz Test Ürünü'), findsOneWidget);
        expect(find.text('İçerik: Veri yetersiz'), findsOneWidget);
        expect(
          find.textContaining(
            'Veri eksikliği ürünün güvenli olduğu anlamına gelmez',
          ),
          findsOneWidget,
        );
      },
    );

    testWidgets('Geçmiş ekranı hata, yeniden deneme ve boş durumlarını gösterir', (
      tester,
    ) async {
      final storage = InMemoryHistoryStorage(shouldFailOnLoad: true);
      await tester.pumpWidget(_buildTestApp(historyStorage: storage));
      await tester.pumpAndSettle();

      await tester.tap(find.text('Geçmiş'));
      await tester.pumpAndSettle();
      expect(find.byType(ErrorView), findsOneWidget);

      storage.shouldFailOnLoad = false;
      await tester.tap(find.text('Tekrar Dene'));
      await tester.pumpAndSettle();
      expect(find.byType(ErrorView), findsNothing);
      expect(find.byType(EmptyView), findsOneWidget);

      await tester.tap(find.text('Örnek Verilerle Dene'));
      await tester.pumpAndSettle();
      expect(find.text('Kakaolu Bisküvi'), findsOneWidget);
    });
  });

  group('ProfileViewModel yerel depolama birim testleri', () {
    test('Kısıtlamaları 4 türe ayırır, yerel kaydeder ve sıfırlar', () async {
      final storage = InMemoryProfileStorage(initial: _completedProfile());
      final vm = ProfileViewModel(storage: storage);

      await Future<void>.delayed(const Duration(milliseconds: 10));
      final initialCount = vm.restrictions.length;

      expect(vm.byKind(RestrictionKind.allergy), isNotEmpty);
      expect(vm.byKind(RestrictionKind.intolerance), isNotEmpty);
      expect(vm.byKind(RestrictionKind.medical), isNotEmpty);
      expect(vm.byKind(RestrictionKind.preference), isNotEmpty);

      await vm.addCustomTerm(
        term: 'Tarçın',
        kind: RestrictionKind.preference,
        warnTraces: false,
      );
      expect(vm.restrictions.length, initialCount + 1);

      final added = vm.restrictions.last;
      expect(added.isCustom, isTrue);
      expect(added.warnTraces, isFalse);

      await vm.toggleWarnTraces(added.id);
      expect(vm.restrictions.last.warnTraces, isTrue);

      await vm.removeRestriction(added.id);
      expect(vm.restrictions.length, initialCount);

      await vm.updateIdentity(
        displayName: 'Yeni İsim',
        avatarId: 'heart',
        customPhotoBase64: base64Encode(_samplePngBytes),
      );
      expect(vm.displayName, 'Yeni İsim');
      expect(vm.avatarId, 'heart');
      expect(vm.customPhotoBase64, isNotNull);

      final reloaded = await storage.loadProfile();
      expect(reloaded.customPhotoBase64, base64Encode(_samplePngBytes));

      await vm.updateIdentity(
        displayName: 'Yeni İsim',
        avatarId: 'heart',
        clearCustomPhoto: true,
      );
      expect(vm.customPhotoBase64, isNull);

      await vm.resetProfile();
      expect(vm.isOnboardingCompleted, isFalse);
      expect(vm.restrictions, isEmpty);
      expect(vm.customPhotoBase64, isNull);
    });
  });

  group('Aşama 6-Faz 2 tek kartlı etiket fotoğrafı okuma widget testleri', () {
    testWidgets(
      'Akıllı etiket okuma kırpmasız çalışır, besin tablosunu ve isteğe bağlı kırpma butonunu gösterir',
      (tester) async {
        String? sentInputType;
        bool? sentConfirmed;
        final mockClient = MockClient((request) async {
          final body = jsonDecode(request.body) as Map<String, dynamic>;
          sentInputType = body['input_type'] as String?;
          sentConfirmed = body['text_confirmed_by_user'] as bool?;
          return _jsonBytes({
            'analysis_id': 'vision-live-1',
            'product_name': body['product_name'] ?? 'Kakaolu Bisküvi',
            'brand': null,
            'barcode': null,
            'input_type': sentInputType ?? 'label_photo',
            'overall_status': 'CONFLICT',
            'status_label_tr': 'Kısıtlamanızla çelişen içerik bulundu',
            'restriction_findings': <dynamic>[],
            'ingredients': <dynamic>[],
            'unknown_ingredients': <String>[],
            'has_cross_contamination_info': true,
            'trace_notice_tr': 'Eser miktarda süt içerebilir.',
            'nutrition': <dynamic>[],
            'scores': null,
            'data_quality': {
              'ingredients': 'sufficient',
              'nutrition': 'insufficient',
              'issues': <String>[],
            },
            'source': {
              'type': 'user_label',
              'label_tr': 'Etiket Fotoğrafı',
              'verification': 'unverified',
            },
            'ai': {'status': 'skipped', 'reason': 'deterministic_rule_engine'},
            'rules_version': '2026.12.1',
            'created_at_utc': '2026-12-06T20:00:00Z',
            'disclaimer_tr':
                'Bu değerlendirme ürün etiketi verisine dayanır, tıbbi tavsiye değildir.',
          }, 200);
        });
        final analysisRepo = AnalysisRepository(
          ApiClient(baseUrl: 'http://10.0.2.2:8000', httpClient: mockClient),
        );
        final fakeOcr = _FakeOcrService(rawTextToReturn: 'yedek metin');

        await tester.pumpWidget(
          _buildTestApp(
            analysisRepository: analysisRepo,
            ocrRepository: _mockVisionOcrRepository(),
            ocrService: fakeOcr,
          ),
        );
        await tester.pumpAndSettle();

        final photoCard = find.text('Etiket Fotoğrafı / Galeri');
        await tester.scrollUntilVisible(photoCard, 200);
        await tester.ensureVisible(photoCard);
        await tester.pumpAndSettle();
        await tester.tap(photoCard);
        await tester.pumpAndSettle();

        await tester.tap(find.text('Fotoğraf Çek'));
        await tester.pumpAndSettle();

        expect(fakeOcr.lastSource, OcrSource.camera);
        expect(find.text('İçindekiler ve besin tablosu okundu'), findsOneWidget);
        await tester.scrollUntilVisible(
          find.text('Kırp ve Yeniden Oku'),
          200,
          scrollable: _verticalScrollable(),
        );
        expect(find.text('Kırp ve Yeniden Oku'), findsOneWidget);
        await tester.scrollUntilVisible(
          find.textContaining('Enerji 486 kcal'),
          -200,
          scrollable: _verticalScrollable(),
        );
        expect(find.textContaining('Enerji 486 kcal'), findsOneWidget);

        final analyzeBtn = find.widgetWithText(
          FilledButton,
          'Metni Onayla ve Analiz Et (4 kısıtlama)',
        );
        await tester.scrollUntilVisible(
          analyzeBtn,
          200,
          scrollable: _verticalScrollable(),
        );
        await tester.ensureVisible(analyzeBtn);
        await tester.pumpAndSettle();
        await tester.tap(analyzeBtn);
        await tester.pumpAndSettle();

        expect(sentInputType, 'label_photo');
        expect(sentConfirmed, isTrue);
        expect(find.text('Analiz Sonucu'), findsOneWidget);
      },
    );

    testWidgets(
      'Sunucu erişilemediğinde cihaz içi okumaya sessizce düşer ve label_photo analizi gönderir',
      (tester) async {
        String? sentInputType;
        bool? sentConfirmed;
        final mockClient = MockClient((request) async {
          final body = jsonDecode(request.body) as Map<String, dynamic>;
          sentInputType = body['input_type'] as String?;
          sentConfirmed = body['text_confirmed_by_user'] as bool?;
          return _jsonBytes({
            'analysis_id': 'ocr-live-1',
            'product_name': 'Kakaolu Gofret',
            'brand': null,
            'barcode': null,
            'input_type': sentInputType ?? 'label_photo',
            'overall_status': 'CONFLICT',
            'status_label_tr': 'Kısıtlamanızla çelişen içerik bulundu',
            'restriction_findings': <dynamic>[],
            'ingredients': <dynamic>[],
            'unknown_ingredients': <String>[],
            'has_cross_contamination_info': true,
            'trace_notice_tr': 'Eser miktarda fındık içerebilir.',
            'nutrition': <dynamic>[],
            'scores': null,
            'data_quality': {
              'ingredients': 'sufficient',
              'nutrition': 'insufficient',
              'issues': <String>[],
            },
            'source': {
              'type': 'user_label',
              'label_tr': 'Etiket Fotoğrafı (OCR)',
              'verification': 'unverified',
            },
            'ai': {'status': 'skipped', 'reason': 'deterministic_rule_engine'},
            'rules_version': '2026.12.1',
            'created_at_utc': '2026-12-06T20:00:00Z',
            'disclaimer_tr':
                'Bu değerlendirme ürün etiketi verisine dayanır, tıbbi tavsiye değildir.',
          }, 200);
        });
        final analysisRepo = AnalysisRepository(
          ApiClient(baseUrl: 'http://10.0.2.2:8000', httpClient: mockClient),
        );
        final fakeOcr = _FakeOcrService(
          rawTextToReturn:
              'ÇITIR GOFRET\n'
              'İçindekiler: Buğday unu, fındık (%8), şeker.\n'
              'Besin Değerleri\nEnerji: 500 kcal\n'
              'Eser miktarda süt içerebilir.',
        );

        await tester.pumpWidget(
          _buildTestApp(analysisRepository: analysisRepo, ocrService: fakeOcr),
        );
        await tester.pumpAndSettle();

        final ocrCard = find.text('Etiket Fotoğrafı / Galeri');
        await tester.scrollUntilVisible(ocrCard, 200);
        await tester.ensureVisible(ocrCard);
        await tester.pumpAndSettle();
        await tester.tap(ocrCard);
        await tester.pumpAndSettle();

        await tester.tap(find.text('Galeriden Seç'));
        await tester.pumpAndSettle();

        expect(fakeOcr.lastSource, OcrSource.gallery);
        expect(
          find.text('İçindekiler bölümü otomatik ayrıştırıldı'),
          findsOneWidget,
        );
        expect(find.text('Karşılaştırmak için büyüt'), findsOneWidget);
        await tester.scrollUntilVisible(
          find.text('Kırp ve Yeniden Oku'),
          200,
          scrollable: _verticalScrollable(),
        );
        expect(find.text('Kırp ve Yeniden Oku'), findsOneWidget);

        final analyzeBtn = find.widgetWithText(
          FilledButton,
          'Metni Onayla ve Analiz Et (4 kısıtlama)',
        );
        await tester.scrollUntilVisible(
          analyzeBtn,
          200,
          scrollable: _verticalScrollable(),
        );
        expect(tester.widget<FilledButton>(analyzeBtn).onPressed, isNotNull);

        await tester.ensureVisible(analyzeBtn);
        await tester.pumpAndSettle();
        await tester.tap(analyzeBtn);
        await tester.pumpAndSettle();

        expect(sentInputType, 'label_photo');
        expect(sentConfirmed, isTrue);
        expect(find.text('Analiz Sonucu'), findsOneWidget);
      },
    );

    testWidgets(
      'Fotoğraftan boş metin döndüğünde açık Türkçe uyarı gösterir',
      (tester) async {
        final fakeOcr = _FakeOcrService(rawTextToReturn: '   ');
        await tester.pumpWidget(_buildTestApp(ocrService: fakeOcr));
        await tester.pumpAndSettle();

        final ocrCard = find.text('Etiket Fotoğrafı / Galeri');
        await tester.scrollUntilVisible(ocrCard, 200);
        await tester.ensureVisible(ocrCard);
        await tester.pumpAndSettle();
        await tester.tap(ocrCard);
        await tester.pumpAndSettle();

        await tester.tap(find.text('Fotoğraf Çek'));
        await tester.pumpAndSettle();

        expect(
          find.textContaining('Fotoğrafta okunabilir metin bulunamadı'),
          findsOneWidget,
        );
      },
    );

    testWidgets(
      'Sunucu ve çevrimdışı okuma birlikte desteklenmediğinde bilgilendirme gösterir',
      (tester) async {
        final fakeOcr = _FakeOcrService(
          supported: false,
          rawTextToReturn: 'örnek',
        );
        await tester.pumpWidget(_buildTestApp(ocrService: fakeOcr));
        await tester.pumpAndSettle();

        final ocrCard = find.text('Etiket Fotoğrafı / Galeri');
        await tester.scrollUntilVisible(ocrCard, 200);
        await tester.ensureVisible(ocrCard);
        await tester.pumpAndSettle();
        await tester.tap(ocrCard);
        await tester.pumpAndSettle();

        await tester.tap(find.text('Fotoğraf Çek'));
        await tester.pumpAndSettle();

        expect(
          find.textContaining('çevrimdışı okuma desteklenmiyor'),
          findsOneWidget,
        );
      },
    );

    testWidgets(
      'Kamera izni reddedildiğinde hata kartını gösterir',
      (tester) async {
        final fakeOcr = _FakeOcrService(
          errorToThrow: const OcrException(
            'Kamera izni verilmedi. Galeriden fotoğraf seçebilirsiniz.',
          ),
        );
        await tester.pumpWidget(_buildTestApp(ocrService: fakeOcr));
        await tester.pumpAndSettle();

        final ocrCard = find.text('Etiket Fotoğrafı / Galeri');
        await tester.scrollUntilVisible(ocrCard, 200);
        await tester.ensureVisible(ocrCard);
        await tester.pumpAndSettle();
        await tester.tap(ocrCard);
        await tester.pumpAndSettle();

        await tester.tap(find.text('Fotoğraf Çek'));
        await tester.pumpAndSettle();

        expect(
          find.textContaining('Kamera izni verilmedi'),
          findsOneWidget,
        );
      },
    );
  });

  group('Aşama 7 Gemini durum ve yapay zekâ eşleştirme gösterimi testleri', () {
    test('AnalysisResult.fromJson AI bilgisini ve match_method alanını ayrıştırır', () {
      final result = AnalysisResult.fromJson({
        'analysis_id': 'ai-1',
        'product_name': 'Örnek Ürün',
        'input_type': 'label_photo',
        'overall_status': 'UNCERTAIN',
        'restriction_findings': <dynamic>[],
        'ingredients': [
          {
            'raw_text': 'özel yağ özütü',
            'canonical_key': 'sunflower_oil',
            'recognized': true,
            'function_category_tr': 'Bitkisel yağ',
            'explanation_tr': 'Ayçiçeği tohumundan elde edilen bitkisel yağ.',
            'match_method': 'ai',
          },
        ],
        'unknown_ingredients': <String>[],
        'has_cross_contamination_info': false,
        'nutrition': <dynamic>[],
        'data_quality': {
          'ingredients': 'partial',
          'nutrition': 'insufficient',
          'issues': <String>[],
        },
        'source': {
          'type': 'user_label',
          'label_tr': 'Etiket Fotoğrafı (Onaylı Metin)',
          'verification': 'unverified',
        },
        'ai': {
          'status': 'used',
          'reason': 'gemini_cache_hit',
          'model': 'gemini-2.5-flash',
          'cached': true,
        },
        'rules_version': '2026.12.2',
        'created_at_utc': '2026-12-08T01:00:00Z',
        'disclaimer_tr': 'Tıbbi tavsiye değildir.',
      });

      expect(result.aiInfo, isNotNull);
      expect(result.aiInfo!.status, 'used');
      expect(result.aiInfo!.cached, isTrue);
      expect(result.aiInfo!.labelTr, contains('önbellekten'));
      expect(result.ingredients.single.isAiAssisted, isTrue);
    });
  });

  group('Aşama 8 kalıcı analiz geçmişi widget testleri', () {
    testWidgets('Boş geçmiş ekranı doğru mesajı gösterir ve örnek yükleme çalışır', (
      tester,
    ) async {
      await tester.pumpWidget(_buildTestApp());
      await tester.pumpAndSettle();

      await tester.tap(find.text('Geçmiş'));
      await tester.pumpAndSettle();

      expect(find.text('Henüz kayıtlı analiz yok'), findsOneWidget);
      await tester.tap(find.text('Örnek Verilerle Dene'));
      await tester.pumpAndSettle();

      expect(find.text('Analiz Geçmişi (4)'), findsOneWidget);
      expect(find.text('Kakaolu Bisküvi'), findsOneWidget);
    });

    testWidgets('Sayfalama, silme ve Geri Al geçmiş ekranında çalışır', (
      tester,
    ) async {
      final storage = InMemoryHistoryStorage(
        initial: MockData.initialAnalyses(),
      );
      await tester.pumpWidget(
        _buildTestApp(historyStorage: storage, historyPageSize: 2),
      );
      await tester.pumpAndSettle();

      await tester.tap(find.text('Geçmiş'));
      await tester.pumpAndSettle();

      // İlk sayfada 2 kayıt görünür, 2 kayıt daha butonu vardır
      final loadMoreBtn = find.text('Daha Fazla Göster (2 kayıt daha)');
      await tester.scrollUntilVisible(
        loadMoreBtn,
        200,
        scrollable: _verticalScrollable(last: true),
      );
      expect(loadMoreBtn, findsOneWidget);
      await tester.ensureVisible(loadMoreBtn);
      await tester.pumpAndSettle();
      await tester.tap(loadMoreBtn);
      await tester.pumpAndSettle();

      await tester.scrollUntilVisible(
        find.text('Sade Pirinç Patlağı'),
        200,
        scrollable: _verticalScrollable(last: true),
      );
      expect(find.text('Sade Pirinç Patlağı'), findsOneWidget);

      // En üste dön ve ilk kaydı sil + Geri Al ile geri getir
      await tester.scrollUntilVisible(
        find.text('Kakaolu Bisküvi'),
        -200,
        scrollable: _verticalScrollable(last: true),
      );
      final deleteBtn = find.byTooltip('Geçmişten sil').first;
      await tester.ensureVisible(deleteBtn);
      await tester.pumpAndSettle();
      await tester.tap(deleteBtn);
      await tester.pumpAndSettle();

      expect(find.text('Analiz Geçmişi (3)'), findsOneWidget);
      expect(find.text('Geri Al'), findsOneWidget);

      await tester.tap(find.text('Geri Al'));
      await tester.pumpAndSettle();
      expect(find.text('Analiz Geçmişi (4)'), findsOneWidget);
    });
  });

  group('Aşama 9-10 tam veri silme ve yeni ekran akışı testleri', () {
    testWidgets(
      'Profili sıfırlama hem yerel profili hem analiz geçmişini tamamen siler',
      (tester) async {
        final profileStorage = InMemoryProfileStorage(
          initial: _completedProfile(),
        );
        final historyStorage = InMemoryHistoryStorage(
          initial: MockData.initialAnalyses(),
        );

        await tester.pumpWidget(
          FoodWiseApp(
            profileStorage: profileStorage,
            historyStorage: historyStorage,
            healthRepository: _okHealthRepository(),
            productRepository: _mockProductRepository(),
            analysisRepository: _mockAnalysisRepository(),
            ocrRepository: _unavailableOcrRepository(),
            entitlementRepository: _mockEntitlementRepository(),
            authSessionService: AuthSessionService(
              storage: InMemoryAuthSessionStorage(
                initialGuestId: 'test_guest_reset',
              ),
            ),
            ocrService: _FakeOcrService(),
          ),
        );
        await tester.pumpAndSettle();

        await tester.tap(find.text('Profil'));
        await tester.pumpAndSettle();

        final resetBtn = find.text('Yerel Profili Sıfırla ve Yeniden Kur');
        await tester.scrollUntilVisible(
          resetBtn,
          200,
          scrollable: _verticalScrollable(last: true),
        );
        await tester.ensureVisible(resetBtn);
        await tester.pumpAndSettle();
        await tester.tap(resetBtn);
        await tester.pumpAndSettle();

        await tester.tap(find.text('Sıfırla'));
        await tester.pumpAndSettle();

        // Kurulum ekranına geri dönmüş ve tüm yerel veriler temizlenmiş olmalı
        expect(find.text('Profilini Oluştur (1/2)'), findsOneWidget);
        expect((await profileStorage.loadProfile()).onboardingCompleted, isFalse);
        expect(await historyStorage.loadAll(), isEmpty);
      },
    );

    testWidgets(
      'Ana sayfadan Eksik Ürün / Besin Verisi Ekle formu açılır ve geçersiz barkodu engeller',
      (tester) async {
        await tester.pumpWidget(_buildTestApp());
        await tester.pumpAndSettle();

        final contribCard = find.text('Eksik Ürün / Besin Verisi Ekle');
        await tester.scrollUntilVisible(
          contribCard,
          200,
          scrollable: _verticalScrollable(),
        );
        await tester.ensureVisible(contribCard);
        await tester.pumpAndSettle();
        await tester.tap(contribCard);
        await tester.pumpAndSettle();

        expect(find.text('Eksik Ürün / Besin Ekle'), findsOneWidget);

        final saveBtn = find.text('Gönder ve Hemen Analiz Et');
        await tester.scrollUntilVisible(
          saveBtn,
          200,
          scrollable: _verticalScrollable(),
        );
        await tester.ensureVisible(saveBtn);
        await tester.pumpAndSettle();
        await tester.tap(saveBtn);
        await tester.pumpAndSettle();

        final barcodeErr = find.text('8 ile 14 hane arasında rakam girin.');
        await tester.scrollUntilVisible(
          barcodeErr,
          -200,
          scrollable: _verticalScrollable(),
        );
        expect(barcodeErr, findsOneWidget);
      },
    );
  });
}
