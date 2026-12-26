import 'dart:async';
import 'dart:convert';
import 'dart:io';

import 'package:flutter/foundation.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:http/http.dart' as http;
import 'package:http/testing.dart';

import 'package:foodwise/config/env.dart';
import 'package:foodwise/core/api_client.dart';
import 'package:foodwise/core/api_exception.dart';
import 'package:foodwise/repositories/health_repository.dart';

void main() {
  group('ApiClient birim testleri', () {
    test('200 OK yanıtında JSON gövdesini ve Bearer başlığını doğru işler', () async {
      String? capturedAuth;
      Uri? capturedUri;

      final mockClient = MockClient((request) async {
        capturedAuth = request.headers['Authorization'];
        capturedUri = request.url;
        return http.Response(
          jsonEncode({
            'status': 'ok',
            'service': 'foodwise-api',
            'version': '0.1.0',
            'environment': 'development',
            'timestamp_utc': '2026-12-06T12:00:00Z',
          }),
          200,
          headers: {'content-type': 'application/json; charset=utf-8'},
        );
      });

      final apiClient = ApiClient(
        baseUrl: 'http://10.0.2.2:8000/',
        httpClient: mockClient,
        getAuthToken: () async => 'ornek-jwt',
      );

      final repo = HealthRepository(apiClient);
      final health = await repo.checkHealth();

      expect(capturedUri.toString(), 'http://10.0.2.2:8000/v1/health');
      expect(capturedAuth, 'Bearer ornek-jwt');
      expect(health.isOk, isTrue);
      expect(health.version, '0.1.0');
    });

    test('charset belirtilmeyen application/json yanıtında Türkçe UTF-8 korunur', () async {
      final mockClient = MockClient((_) async {
        return http.Response.bytes(
          utf8.encode(jsonEncode({'name': 'İçeriksiz Çilekli Yoğurt'})),
          200,
          headers: {'content-type': 'application/json'},
        );
      });

      final apiClient = ApiClient(
        baseUrl: 'http://10.0.2.2:8000',
        httpClient: mockClient,
      );

      final result = await apiClient.getJson('/v1/products/8690000000001');
      expect(result['name'], 'İçeriksiz Çilekli Yoğurt');
    });

    test('Standart backend 404 hata JSON\'unu ApiException\'a çevirir', () async {
      final mockClient = MockClient((_) async {
        return http.Response(
          jsonEncode({
            'error': {
              'code': 'PRODUCT_NOT_FOUND',
              'message': 'Ürün bulunamadı.',
              'suggested_action': 'SCAN_LABEL',
            },
          }),
          404,
          headers: {'content-type': 'application/json; charset=utf-8'},
        );
      });

      final apiClient = ApiClient(
        baseUrl: 'http://10.0.2.2:8000',
        httpClient: mockClient,
      );

      await expectLater(
        () => apiClient.getJson('/v1/products/000'),
        throwsA(
          isA<ApiException>()
              .having((e) => e.type, 'type', ApiErrorType.notFound)
              .having((e) => e.code, 'code', 'PRODUCT_NOT_FOUND')
              .having((e) => e.message, 'message', 'Ürün bulunamadı.')
              .having((e) => e.suggestedAction, 'suggestedAction', 'SCAN_LABEL'),
        ),
      );
    });

    test('SocketException durumunda anlaşılır ağ hatası fırlatır', () async {
      final mockClient = MockClient((_) async {
        throw const SocketException('Connection refused');
      });

      final apiClient = ApiClient(
        baseUrl: 'http://10.0.2.2:8000',
        httpClient: mockClient,
      );

      await expectLater(
        () => apiClient.getJson('/v1/health'),
        throwsA(
          isA<ApiException>()
              .having((e) => e.type, 'type', ApiErrorType.network)
              .having((e) => e.code, 'code', 'NETWORK_ERROR'),
        ),
      );
    });

    test('Zaman aşımında TimeoutException yakalanır', () async {
      final mockClient = MockClient((_) async {
        throw TimeoutException('Timed out');
      });

      final apiClient = ApiClient(
        baseUrl: 'http://10.0.2.2:8000',
        httpClient: mockClient,
      );

      await expectLater(
        () => apiClient.getJson('/v1/health'),
        throwsA(
          isA<ApiException>()
              .having((e) => e.type, 'type', ApiErrorType.timeout)
              .having((e) => e.code, 'code', 'TIMEOUT'),
        ),
      );
    });

    test('500 sunucu hatasında ApiErrorType.server döner', () async {
      final mockClient = MockClient((_) async {
        return http.Response('Internal Server Error', 500);
      });

      final apiClient = ApiClient(
        baseUrl: 'http://10.0.2.2:8000',
        httpClient: mockClient,
      );

      await expectLater(
        () => apiClient.getJson('/v1/health'),
        throwsA(
          isA<ApiException>()
              .having((e) => e.type, 'type', ApiErrorType.server)
              .having((e) => e.statusCode, 'statusCode', 500),
        ),
      );
    });
  });

  group('AppEnv platform URL çözümleme testleri', () {
    test('Android için 10.0.2.2, Web ve Windows için 127.0.0.1 döner', () {
      expect(
        AppEnv.resolveApiBaseUrl(
          isWeb: false,
          platform: TargetPlatform.android,
        ),
        'http://10.0.2.2:8000',
      );
      expect(
        AppEnv.resolveApiBaseUrl(
          isWeb: true,
          platform: TargetPlatform.android,
        ),
        'http://127.0.0.1:8000',
      );
      expect(
        AppEnv.resolveApiBaseUrl(
          isWeb: false,
          platform: TargetPlatform.windows,
        ),
        'http://127.0.0.1:8000',
      );
      expect(
        AppEnv.resolveApiBaseUrl(
          overrideUrl: 'http://192.168.1.50:8000',
          isWeb: false,
          platform: TargetPlatform.android,
        ),
        'http://192.168.1.50:8000',
      );
      expect(
        AppEnv.resolveApiBaseUrl(
          overrideUrl: '  https://foodwise-api-demo.a.run.app/  ',
          isWeb: false,
          platform: TargetPlatform.iOS,
        ),
        'https://foodwise-api-demo.a.run.app',
      );
      expect(
        AppEnv.resolveApiBaseUrl(
          isWeb: false,
          platform: TargetPlatform.iOS,
        ),
        'http://127.0.0.1:8000',
      );
    });
  });
}
