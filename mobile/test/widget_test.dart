import 'dart:convert';
import 'dart:io';

import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:http/http.dart' as http;
import 'package:http/testing.dart';

import 'package:foodwise/app.dart';
import 'package:foodwise/core/api_client.dart';
import 'package:foodwise/core/widgets/empty_view.dart';
import 'package:foodwise/core/widgets/error_view.dart';
import 'package:foodwise/core/widgets/loading_view.dart';
import 'package:foodwise/data/mock_data.dart';
import 'package:foodwise/features/profile/profile_view_model.dart';
import 'package:foodwise/models/enums.dart';
import 'package:foodwise/models/user_restriction.dart';
import 'package:foodwise/repositories/health_repository.dart';
import 'package:foodwise/repositories/product_repository.dart';
import 'package:foodwise/repositories/profile_repository.dart';
import 'package:foodwise/services/auth_service.dart';

http.Response _jsonBytes(Object data, int statusCode) {
  return http.Response.bytes(
    utf8.encode(jsonEncode(data)),
    statusCode,
    headers: {'content-type': 'application/json'},
  );
}

class _FakeAuthService extends AuthService {
  _FakeAuthService({bool signedIn = true})
    : _signedIn = signedIn,
      _email = signedIn ? 'test@foodwise.test' : null,
      _userId = signedIn ? 'user-test-1' : null;

  bool _signedIn;
  String? _email;
  String? _userId;

  @override
  bool get isConfigured => true;

  @override
  bool get isAuthenticated => _signedIn;

  @override
  String? get userId => _userId;

  @override
  String? get userEmail => _email;

  @override
  String? get accessToken => _signedIn ? 'fake-jwt-token' : null;

  @override
  Future<void> signIn({
    required String email,
    required String password,
  }) async {
    _signedIn = true;
    _email = email;
    _userId = 'user-test-1';
    notifyListeners();
  }

  @override
  Future<bool> signUp({
    required String email,
    required String password,
    String? displayName,
  }) async {
    await signIn(email: email, password: password);
    return true;
  }

  @override
  Future<void> signOut() async {
    _signedIn = false;
    _email = null;
    _userId = null;
    notifyListeners();
  }
}

ProfileRepository _mockProfileRepository({
  bool initialConsent = true,
  List<UserRestriction>? initialRestrictions,
}) {
  var hasConsent = initialConsent;
  var restrictions = List<UserRestriction>.from(
    initialRestrictions ??
        (initialConsent ? MockData.initialUserRestrictions() : const []),
  );
  var nextId = 50;

  Map<String, dynamic> serializeProfile() => {
    'user_id': 'user-test-1',
    'display_name': 'Test Öğrenci',
    'email': 'test@foodwise.test',
    'health_consent_at': hasConsent ? '2026-12-06T12:00:00Z' : null,
    'has_health_consent': hasConsent,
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

  final catalogJson = [
    for (final c in MockData.restrictionCatalog)
      {
        'code': c.code,
        'name_tr': c.nameTr,
        'group_type': 'allergen',
        'default_kind': restrictionKindToApi(c.defaultKind),
        'is_major_allergen': c.isMajorAllergen,
      },
  ];

  final mockClient = MockClient((request) async {
    if (request.url.path == '/v1/restrictions' && request.method == 'GET') {
      return _jsonBytes(catalogJson, 200);
    }
    if (request.url.path == '/v1/me/profile' && request.method == 'GET') {
      return _jsonBytes(serializeProfile(), 200);
    }
    if (request.url.path == '/v1/me/consent' && request.method == 'POST') {
      final body = jsonDecode(request.body) as Map<String, dynamic>;
      hasConsent = body['granted'] as bool;
      if (!hasConsent) restrictions = [];
      return _jsonBytes(serializeProfile(), 200);
    }
    if (request.url.path == '/v1/me/restrictions' && request.method == 'PUT') {
      if (!hasConsent) {
        return _jsonBytes({
          'error': {
            'code': 'HEALTH_CONSENT_REQUIRED',
            'message': 'Açık rıza gerekli.',
          },
        }, 403);
      }
      final body = jsonDecode(request.body) as Map<String, dynamic>;
      final rawItems = body['restrictions'] as List<dynamic>;
      restrictions = rawItems.map((e) {
        final m = e as Map<String, dynamic>;
        final code = m['restriction_code'] as String?;
        final custom = m['custom_term'] as String?;
        final catalogMatch = code != null
            ? MockData.restrictionCatalog
                .where((o) => o.code == code)
                .firstOrNull
            : null;
        return UserRestriction(
          id: 'ur-${nextId++}',
          restrictionCode: code,
          customTerm: custom,
          displayName: catalogMatch?.nameTr ?? custom ?? code ?? 'Kısıtlama',
          kind: restrictionKindFromApi(m['kind'] as String?),
          warnTraces: m['warn_traces'] as bool? ?? false,
        );
      }).toList();
      return _jsonBytes(serializeProfile(), 200);
    }
    if (request.url.path == '/v1/me' && request.method == 'DELETE') {
      restrictions = [];
      hasConsent = false;
      return _jsonBytes({'deleted': true, 'message': 'Silindi.'}, 200);
    }
    return _jsonBytes({'error': {'code': 'NOT_FOUND', 'message': 'Yok'}}, 404);
  });

  return ProfileRepository(
    ApiClient(baseUrl: 'http://10.0.2.2:8000', httpClient: mockClient),
  );
}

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

Widget _buildTestApp({
  bool signedIn = true,
  bool initialConsent = true,
  HealthRepository? healthRepository,
  ProductRepository? productRepository,
}) {
  return FoodWiseApp(
    authService: _FakeAuthService(signedIn: signedIn),
    healthRepository: healthRepository ?? _okHealthRepository(),
    productRepository: productRepository ?? _mockProductRepository(),
    profileRepository: _mockProfileRepository(initialConsent: initialConsent),
  );
}

void main() {
  group('FoodWise Aşama 1-4 arayüz, bağlantı, auth ve KVKK testleri', () {
    testWidgets('Backend bağlıyken Ana Sayfa bağlantı durumunu gösterir', (
      tester,
    ) async {
      await tester.pumpWidget(_buildTestApp());
      await tester.pumpAndSettle();

      expect(find.text('Backend bağlı'), findsOneWidget);
      expect(find.text('foodwise-api · v0.1.0'), findsOneWidget);
    });

    testWidgets(
      'Backend kapalıyken anlamlı hata gösterir ve Tekrar Dene ile bağlanır',
      (tester) async {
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

        await tester.pumpWidget(_buildTestApp(healthRepository: repo));
        await tester.pumpAndSettle();

        expect(find.text('Backend bağlantısı yok'), findsOneWidget);
        await tester.tap(find.text('Tekrar Dene'));
        await tester.pumpAndSettle();

        expect(find.text('Backend bağlı'), findsOneWidget);
      },
    );

    testWidgets(
      'Giriş yapılmamış kullanıcı Profil sekmesinde giriş çağrısı görür',
      (tester) async {
        await tester.pumpWidget(_buildTestApp(signedIn: false));
        await tester.pumpAndSettle();

        await tester.tap(find.text('Profil'));
        await tester.pumpAndSettle();

        expect(
          find.text('Kişisel profiliniz için giriş yapın'),
          findsOneWidget,
        );
        expect(find.text('Giriş Yap / Kayıt Ol'), findsOneWidget);
      },
    );

    testWidgets(
      'KVKK açık rızası verilmeden kısıtlama eklenemez; onaylayınca açılır',
      (tester) async {
        await tester.pumpWidget(
          _buildTestApp(signedIn: true, initialConsent: false),
        );
        await tester.pumpAndSettle();

        await tester.tap(find.text('Profil'));
        await tester.pumpAndSettle();

        expect(
          find.text('KVKK Aydınlatma ve Sağlık Verisi Açık Rızası'),
          findsOneWidget,
        );
        expect(find.text('Kısıtlama Ekle'), findsNothing);

        await tester.tap(find.text('Okudum, Açık Rıza Veriyorum'));
        await tester.pumpAndSettle();

        expect(find.text('Kısıtlama Ekle'), findsOneWidget);
      },
    );

    testWidgets('Ana sekmeler arası geçiş ve 4 kısıtlama grubu çalışır', (
      tester,
    ) async {
      await tester.pumpWidget(_buildTestApp());
      await tester.pumpAndSettle();

      await tester.tap(find.text('Geçmiş'));
      await tester.pumpAndSettle();
      expect(find.text('Analiz Geçmişi'), findsOneWidget);

      await tester.tap(find.text('Profil'));
      await tester.pumpAndSettle();
      expect(find.text('Beslenme Profilim'), findsOneWidget);
      expect(find.text('Alerji'), findsOneWidget);

      await tester.scrollUntilVisible(
        find.text('Kişisel Tercih'),
        200,
        scrollable: find.byType(Scrollable).last,
      );
      expect(find.text('Kişisel Tercih'), findsOneWidget);
    });

    testWidgets(
      'Çelişki bulunmayan üründe "Güvenli" denmez ve çapraz bulaşma notu görünür',
      (tester) async {
        await tester.pumpWidget(_buildTestApp());
        await tester.pumpAndSettle();

        await tester.scrollUntilVisible(
          find.text('Sade Pirinç Patlağı'),
          200,
        );
        await tester.tap(find.text('Sade Pirinç Patlağı'));
        await tester.pumpAndSettle();

        expect(
          find.text('Bilinen içeriklerde çelişki bulunamadı'),
          findsOneWidget,
        );
        expect(find.text('Güvenli'), findsNothing);
        expect(
          find.textContaining(
            'Etiket üzerinde çapraz bulaşma bilgisi bulunamadı',
          ),
          findsOneWidget,
        );
      },
    );

    testWidgets(
      'Çelişki içeren üründe kaynak ve veri yeterliliği rozetleri görünür',
      (tester) async {
        await tester.pumpWidget(_buildTestApp());
        await tester.pumpAndSettle();

        await tester.scrollUntilVisible(find.text('Kakaolu Bisküvi'), 200);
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
        await tester.pumpWidget(_buildTestApp());
        await tester.pumpAndSettle();

        await tester.scrollUntilVisible(find.text('Yulaflı Meyve Barı'), 200);
        await tester.tap(find.text('Yulaflı Meyve Barı'));
        await tester.pumpAndSettle();

        expect(find.text('Belirsiz — etiketi kontrol edin'), findsOneWidget);
        await tester.scrollUntilVisible(
          find.text('Tanınmayan veya Belirsiz İçerikler'),
          200,
          scrollable: find.byType(Scrollable).last,
        );
        expect(
          find.text('Tanınmayan veya Belirsiz İçerikler'),
          findsOneWidget,
        );
      },
    );

    testWidgets(
      'Etiket giriş ekranında kullanıcı onayı olmadan analiz butonu pasiftir',
      (tester) async {
        await tester.pumpWidget(_buildTestApp());
        await tester.pumpAndSettle();

        await tester.scrollUntilVisible(
          find.text('İçerik Listesini Manuel Gir'),
          200,
        );
        final manualCard = find.text('İçerik Listesini Manuel Gir');
        await tester.ensureVisible(manualCard);
        await tester.pumpAndSettle();
        await tester.tap(manualCard);
        await tester.pumpAndSettle();

        final buttonFinder = find.widgetWithText(
          FilledButton,
          'İçerikleri Analiz Et (Aşama 5)',
        );
        expect(tester.widget<FilledButton>(buttonFinder).onPressed, isNull);

        await tester.enterText(
          find.widgetWithText(TextField, 'İçindekiler metni'),
          'Pirinç unu, tuz',
        );
        await tester.pump();
        expect(tester.widget<FilledButton>(buttonFinder).onPressed, isNull);

        await tester.tap(find.byType(CheckboxListTile));
        await tester.pump();
        expect(tester.widget<FilledButton>(buttonFinder).onPressed, isNotNull);
      },
    );

    testWidgets(
      'Barkod ekranı bilinen ürünü açar, kaynak ve veri yeterliliği gösterir',
      (tester) async {
        await tester.pumpWidget(_buildTestApp());
        await tester.pumpAndSettle();

        await tester.scrollUntilVisible(find.text('Barkod Tara'), 200);
        await tester.tap(find.text('Barkod Tara'));
        await tester.pumpAndSettle();

        expect(find.text('Kamerayı Aç ve Barkod Tara'), findsOneWidget);

        final nutellaChip = find.text('3017620422003 (Nutella · 100g)');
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
      },
    );

    testWidgets(
      'Barkod bulunamadığında barkod korunarak etiket girişine gider',
      (tester) async {
        await tester.pumpWidget(_buildTestApp());
        await tester.pumpAndSettle();

        await tester.scrollUntilVisible(find.text('Barkod Tara'), 200);
        await tester.tap(find.text('Barkod Tara'));
        await tester.pumpAndSettle();

        final notFoundChip = find.text('8699999999999 (Bulunamayan)');
        await tester.ensureVisible(notFoundChip);
        await tester.pumpAndSettle();
        await tester.tap(notFoundChip);
        await tester.pumpAndSettle();

        expect(find.text('Ürün bulunamadı (8699999999999)'), findsOneWidget);
        final enterLabelBtn = find.text('Bu Barkodla Etiket Gir');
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

        await tester.scrollUntilVisible(find.text('Barkod Tara'), 200);
        await tester.tap(find.text('Barkod Tara'));
        await tester.pumpAndSettle();

        await tester.enterText(find.byType(TextField).first, '8690000000009');
        await tester.tap(find.text('Open Food Facts\'te Sorgula'));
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

    testWidgets('Geçmiş ekranı yükleniyor, hata ve boş durumlarını gösterir', (
      tester,
    ) async {
      await tester.pumpWidget(_buildTestApp());
      await tester.pumpAndSettle();

      await tester.tap(find.text('Geçmiş'));
      await tester.pumpAndSettle();

      await tester.tap(find.byIcon(Icons.more_vert));
      await tester.pumpAndSettle();
      await tester.tap(find.text('Yükleniyor durumu'));
      await tester.pump();
      await tester.pump(const Duration(milliseconds: 200));
      expect(find.byType(LoadingView), findsOneWidget);

      await tester.tap(find.byIcon(Icons.more_vert));
      await tester.pump();
      await tester.pump(const Duration(milliseconds: 300));
      await tester.tap(find.text('Hata durumu'));
      await tester.pumpAndSettle();
      expect(find.byType(ErrorView), findsOneWidget);

      await tester.tap(find.text('Tekrar Dene'));
      await tester.pumpAndSettle();
      expect(find.byType(ErrorView), findsNothing);
      expect(find.text('Kakaolu Bisküvi'), findsOneWidget);

      await tester.tap(find.byIcon(Icons.more_vert));
      await tester.pumpAndSettle();
      await tester.tap(find.text('Boş liste durumu'));
      await tester.pumpAndSettle();
      expect(find.byType(EmptyView), findsOneWidget);
    });
  });

  group('ProfileViewModel birim testleri', () {
    test('Kısıtlamaları 4 türe ayırır ve backend üzerinden ekleme/silme yapar', () async {
      final auth = _FakeAuthService(signedIn: true);
      final repo = _mockProfileRepository(initialConsent: true);
      final vm = ProfileViewModel(authService: auth, repository: repo);

      await Future<void>.delayed(const Duration(milliseconds: 20));
      final initialCount = vm.restrictions.length;

      expect(vm.byKind(RestrictionKind.allergy), isNotEmpty);
      expect(vm.byKind(RestrictionKind.intolerance), isNotEmpty);
      expect(vm.byKind(RestrictionKind.medical), isNotEmpty);
      expect(vm.byKind(RestrictionKind.preference), isNotEmpty);

      final addedOk = await vm.addCustomTerm(
        term: 'Tarçın',
        kind: RestrictionKind.preference,
        warnTraces: false,
      );
      expect(addedOk, isTrue);
      expect(vm.restrictions.length, initialCount + 1);

      final added = vm.restrictions.last;
      expect(added.isCustom, isTrue);
      expect(added.warnTraces, isFalse);

      await vm.toggleWarnTraces(added.id);
      expect(vm.restrictions.last.warnTraces, isTrue);

      await vm.removeRestriction(vm.restrictions.last.id);
      expect(vm.restrictions.length, initialCount);
    });
  });
}
