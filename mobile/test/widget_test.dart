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
import 'package:foodwise/features/profile/profile_view_model.dart';
import 'package:foodwise/models/enums.dart';
import 'package:foodwise/repositories/health_repository.dart';
import 'package:foodwise/repositories/product_repository.dart';

/// Testlerde gerçek ağ çağrısı yapmadan başarılı `/v1/health` yanıtı döner.
HealthRepository _okHealthRepository() {
  final mockClient = MockClient((_) async {
    return http.Response(
      jsonEncode({
        'status': 'ok',
        'service': 'foodwise-api',
        'version': '0.1.0',
        'environment': 'development',
        'timestamp_utc': '2026-12-06T12:00:00Z',
      }),
      200,
    );
  });
  return HealthRepository(
    ApiClient(baseUrl: 'http://10.0.2.2:8000', httpClient: mockClient),
  );
}

/// Bilinen, içeriksiz ve bulunamayan barkod senaryolarını simüle eder.
ProductRepository _mockProductRepository() {
  http.Response jsonBytes(Map<String, dynamic> data, int statusCode) {
    return http.Response.bytes(
      utf8.encode(jsonEncode(data)),
      statusCode,
      headers: {'content-type': 'application/json'},
    );
  }

  final mockClient = MockClient((request) async {
    if (request.url.path.endsWith('/3017620422003')) {
      return jsonBytes({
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
      return jsonBytes({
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
    return jsonBytes({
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

void main() {
  group('FoodWise Aşama 1-2 arayüz, bağlantı ve navigasyon testleri', () {
    testWidgets('Backend bağlıyken Ana Sayfa yeşil bağlantı durumunu gösterir', (
      tester,
    ) async {
      await tester.pumpWidget(
        FoodWiseApp(healthRepository: _okHealthRepository()),
      );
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
          return http.Response(
            jsonEncode({
              'status': 'ok',
              'service': 'foodwise-api',
              'version': '0.1.0',
              'environment': 'development',
              'timestamp_utc': '2026-12-06T12:00:00Z',
            }),
            200,
          );
        });

        final repo = HealthRepository(
          ApiClient(baseUrl: 'http://10.0.2.2:8000', httpClient: mockClient),
        );

        await tester.pumpWidget(FoodWiseApp(healthRepository: repo));
        await tester.pumpAndSettle();

        expect(find.text('Backend bağlantısı yok'), findsOneWidget);
        expect(find.textContaining('Sunucuya ulaşılamadı'), findsOneWidget);

        await tester.tap(find.text('Tekrar Dene'));
        await tester.pumpAndSettle();

        expect(find.text('Backend bağlı'), findsOneWidget);
      },
    );

    testWidgets('Ana sekmeler arası geçiş çalışır', (tester) async {
      await tester.pumpWidget(
        FoodWiseApp(healthRepository: _okHealthRepository()),
      );
      await tester.pumpAndSettle();

      expect(find.text('FoodWise'), findsOneWidget);
      expect(find.text('Ürün Analiz Et'), findsOneWidget);

      // Geçmiş sekmesine geç
      await tester.tap(find.text('Geçmiş'));
      await tester.pumpAndSettle();
      expect(find.text('Analiz Geçmişi'), findsOneWidget);

      // Profil sekmesine geç ve 4 kısıtlama grubunun ayrıldığını doğrula
      await tester.tap(find.text('Profil'));
      await tester.pumpAndSettle();
      expect(find.text('Beslenme Profilim'), findsOneWidget);
      expect(find.text('Alerji'), findsOneWidget);
      expect(find.text('Gıda İntoleransı'), findsOneWidget);

      await tester.scrollUntilVisible(
        find.text('Hastalık Kaynaklı'),
        200,
        scrollable: find.byType(Scrollable).last,
      );
      expect(find.text('Hastalık Kaynaklı'), findsOneWidget);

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
        await tester.pumpWidget(
          FoodWiseApp(healthRepository: _okHealthRepository()),
        );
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
        await tester.pumpWidget(
          FoodWiseApp(healthRepository: _okHealthRepository()),
        );
        await tester.pumpAndSettle();

        await tester.scrollUntilVisible(
          find.text('Kakaolu Bisküvi'),
          200,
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
          FoodWiseApp(healthRepository: _okHealthRepository()),
        );
        await tester.pumpAndSettle();

        await tester.scrollUntilVisible(
          find.text('Yulaflı Meyve Barı'),
          200,
        );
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
        await tester.pumpWidget(
          FoodWiseApp(healthRepository: _okHealthRepository()),
        );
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
        await tester.pumpWidget(
          FoodWiseApp(
            healthRepository: _okHealthRepository(),
            productRepository: _mockProductRepository(),
          ),
        );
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
        expect(find.text('İçerik: Veri yeterli'), findsOneWidget);
      },
    );

    testWidgets(
      'Barkod bulunamadığında kullanıcıyı barkodu koruyarak etiket girişine yönlendirir',
      (tester) async {
        await tester.pumpWidget(
          FoodWiseApp(
            healthRepository: _okHealthRepository(),
            productRepository: _mockProductRepository(),
          ),
        );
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
        await tester.pumpWidget(
          FoodWiseApp(
            healthRepository: _okHealthRepository(),
            productRepository: _mockProductRepository(),
          ),
        );
        await tester.pumpAndSettle();

        await tester.scrollUntilVisible(find.text('Barkod Tara'), 200);
        await tester.tap(find.text('Barkod Tara'));
        await tester.pumpAndSettle();

        await tester.enterText(
          find.byType(TextField).first,
          '8690000000009',
        );
        await tester.tap(find.text('Open Food Facts\'te Sorgula'));
        await tester.pumpAndSettle();

        expect(find.text('İçeriksiz Test Ürünü'), findsOneWidget);
        expect(find.text('İçerik: Veri yetersiz'), findsOneWidget);
        expect(
          find.textContaining('Veri eksikliği ürünün güvenli olduğu anlamına gelmez'),
          findsOneWidget,
        );
      },
    );

    testWidgets('Geçmiş ekranı yükleniyor, hata ve boş durumlarını gösterir', (
      tester,
    ) async {
      await tester.pumpWidget(
        FoodWiseApp(healthRepository: _okHealthRepository()),
      );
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
    test('Kısıtlamaları 4 türe ayırır ve ekleme/çıkarma yapar', () {
      final vm = ProfileViewModel();
      final initialCount = vm.restrictions.length;

      expect(vm.byKind(RestrictionKind.allergy), isNotEmpty);
      expect(vm.byKind(RestrictionKind.intolerance), isNotEmpty);
      expect(vm.byKind(RestrictionKind.medical), isNotEmpty);
      expect(vm.byKind(RestrictionKind.preference), isNotEmpty);

      vm.addCustomTerm(
        term: 'Tarçın',
        kind: RestrictionKind.preference,
        warnTraces: false,
      );
      expect(vm.restrictions.length, initialCount + 1);

      final added = vm.restrictions.last;
      expect(added.isCustom, isTrue);
      expect(added.warnTraces, isFalse);

      vm.toggleWarnTraces(added.id);
      expect(vm.restrictions.last.warnTraces, isTrue);

      vm.removeRestriction(added.id);
      expect(vm.restrictions.length, initialCount);
    });
  });
}
