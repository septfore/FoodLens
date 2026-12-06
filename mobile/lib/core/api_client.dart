import 'dart:async';
import 'dart:convert';
import 'dart:io';

import 'package:flutter/foundation.dart';
import 'package:http/http.dart' as http;

import 'api_exception.dart';

/// Backend'e giden tüm HTTP isteklerinin geçtiği tek kapı istemci.
///
/// Sorumlulukları:
/// - Temel URL birleştirme
/// - Ortak başlıkları (`Accept`, `Content-Type`, varsa `Authorization`) ekleme
/// - Zaman aşımı (`timeout`) uygulama
/// - Ağ / zaman aşımı / JSON / HTTP hata kodlarını `ApiException`'a çevirme
class ApiClient {
  ApiClient({
    required String baseUrl,
    http.Client? httpClient,
    this.timeout = const Duration(seconds: 8),
    this.getAuthToken,
  }) : _baseUrl = _stripTrailingSlash(baseUrl),
       _httpClient = httpClient ?? http.Client(),
       _ownsClient = httpClient == null;

  final String _baseUrl;
  final http.Client _httpClient;
  final bool _ownsClient;
  final Duration timeout;
  final Future<String?> Function()? getAuthToken;

  String get baseUrl => _baseUrl;

  Future<Map<String, dynamic>> getJson(
    String path, {
    Map<String, String>? queryParameters,
  }) async {
    final uri = _buildUri(path, queryParameters: queryParameters);
    final headers = await _buildHeaders();

    return _send(() => _httpClient.get(uri, headers: headers));
  }

  Future<Map<String, dynamic>> postJson(
    String path, {
    Map<String, dynamic>? body,
  }) async {
    final uri = _buildUri(path);
    final headers = await _buildHeaders(hasJsonBody: true);

    return _send(
      () => _httpClient.post(
        uri,
        headers: headers,
        body: jsonEncode(body ?? const <String, dynamic>{}),
      ),
    );
  }

  Future<Map<String, dynamic>> putJson(
    String path, {
    Map<String, dynamic>? body,
  }) async {
    final uri = _buildUri(path);
    final headers = await _buildHeaders(hasJsonBody: true);

    return _send(
      () => _httpClient.put(
        uri,
        headers: headers,
        body: jsonEncode(body ?? const <String, dynamic>{}),
      ),
    );
  }

  Future<Map<String, dynamic>> deleteJson(String path) async {
    final uri = _buildUri(path);
    final headers = await _buildHeaders();

    return _send(() => _httpClient.delete(uri, headers: headers));
  }

  void dispose() {
    if (_ownsClient) {
      _httpClient.close();
    }
  }

  Uri _buildUri(String path, {Map<String, String>? queryParameters}) {
    final normalizedPath = path.startsWith('/') ? path : '/$path';
    final uri = Uri.parse('$_baseUrl$normalizedPath');
    if (queryParameters == null || queryParameters.isEmpty) {
      return uri;
    }
    return uri.replace(queryParameters: queryParameters);
  }

  Future<Map<String, String>> _buildHeaders({bool hasJsonBody = false}) async {
    final headers = <String, String>{
      'Accept': 'application/json',
      if (hasJsonBody) 'Content-Type': 'application/json; charset=utf-8',
    };

    // Aşama 4'te Supabase Auth eklendiğinde JWT burada otomatik eklenecek.
    final token = await getAuthToken?.call();
    if (token != null && token.isNotEmpty) {
      headers['Authorization'] = 'Bearer $token';
    }
    return headers;
  }

  Future<Map<String, dynamic>> _send(
    Future<http.Response> Function() request,
  ) async {
    http.Response response;
    try {
      response = await request().timeout(timeout);
    } on TimeoutException catch (e) {
      if (kDebugMode) {
        debugPrint('ApiClient timeout ($_baseUrl): $e');
      }
      throw const ApiException(
        type: ApiErrorType.timeout,
        code: 'TIMEOUT',
        message: 'Sunucu zamanında yanıt vermedi. Lütfen tekrar deneyin.',
      );
    } on SocketException catch (e) {
      if (kDebugMode) {
        debugPrint('ApiClient socket error ($_baseUrl): $e');
      }
      throw const ApiException(
        type: ApiErrorType.network,
        code: 'NETWORK_ERROR',
        message:
            'Sunucuya ulaşılamadı. Backend çalışıyor mu ve bağlantınız açık mı kontrol edin.',
      );
    } on http.ClientException catch (e) {
      if (kDebugMode) {
        debugPrint('ApiClient HTTP client error ($_baseUrl): $e');
      }
      throw const ApiException(
        type: ApiErrorType.network,
        code: 'CLIENT_ERROR',
        message: 'Ağ bağlantısı kurulamadı. Lütfen bağlantınızı kontrol edin.',
      );
    }

    return _handleResponse(response);
  }

  Map<String, dynamic> _handleResponse(http.Response response) {
    // FastAPI `application/json` yanıtlarında `charset=utf-8` başlıkta yoksa
    // `response.body` Latin-1 varsayımıyla Türkçe karakterleri bozabilir.
    // Bu nedenle ham baytları her zaman doğrudan UTF-8 olarak çözüyoruz.
    final bodyText = utf8.decode(response.bodyBytes, allowMalformed: true);
    final decoded = _tryDecodeJson(bodyText);

    if (response.statusCode >= 200 && response.statusCode < 300) {
      if (bodyText.trim().isEmpty) {
        return const <String, dynamic>{};
      }
      if (decoded is Map<String, dynamic>) {
        return decoded;
      }
      throw ApiException(
        type: ApiErrorType.invalidResponse,
        statusCode: response.statusCode,
        code: 'INVALID_JSON',
        message: 'Sunucudan beklenmeyen biçimde yanıt alındı.',
      );
    }

    // Backend'in standart {"error": {"code", "message", "suggested_action"}} biçimi
    String? errorCode;
    String? errorMessage;
    String? suggestedAction;

    if (decoded is Map<String, dynamic> &&
        decoded['error'] is Map<String, dynamic>) {
      final err = decoded['error'] as Map<String, dynamic>;
      errorCode = err['code'] as String?;
      errorMessage = err['message'] as String?;
      suggestedAction = err['suggested_action'] as String?;
    }

    final type = _errorTypeFromStatus(response.statusCode);
    throw ApiException(
      type: type,
      statusCode: response.statusCode,
      code: errorCode ?? 'HTTP_${response.statusCode}',
      message: errorMessage ?? _defaultMessageForType(type),
      suggestedAction: suggestedAction,
    );
  }

  Object? _tryDecodeJson(String body) {
    if (body.trim().isEmpty) return null;
    try {
      return jsonDecode(body);
    } on FormatException {
      return null;
    }
  }

  ApiErrorType _errorTypeFromStatus(int statusCode) {
    if (statusCode == 401 || statusCode == 403) {
      return ApiErrorType.unauthorized;
    }
    if (statusCode == 404) return ApiErrorType.notFound;
    if (statusCode == 400 || statusCode == 422) return ApiErrorType.validation;
    if (statusCode >= 500) return ApiErrorType.server;
    return ApiErrorType.unknown;
  }

  String _defaultMessageForType(ApiErrorType type) => switch (type) {
    ApiErrorType.unauthorized => 'Bu işlem için oturum açmanız gerekiyor.',
    ApiErrorType.notFound => 'İstenen kayıt bulunamadı.',
    ApiErrorType.validation => 'Gönderilen bilgiler geçersiz.',
    ApiErrorType.server => 'Sunucu tarafında geçici bir hata oluştu.',
    _ => 'İstek tamamlanamadı. Lütfen tekrar deneyin.',
  };

  static String _stripTrailingSlash(String url) {
    return url.endsWith('/') ? url.substring(0, url.length - 1) : url;
  }
}
