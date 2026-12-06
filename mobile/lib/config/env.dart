import 'package:flutter/foundation.dart';

/// Ortam ayarlarını derleme parametrelerinden (`--dart-define`) okur.
///
/// Gizli API anahtarları (`SUPABASE_SECRET_KEY`, `GEMINI_API_KEY` vb.) asla
/// mobil uygulamaya konmaz; yalnızca backend `.env` dosyasında kalır.
class AppEnv {
  AppEnv._();

  static const String _definedApiBaseUrl = String.fromEnvironment(
    'API_BASE_URL',
  );

  /// Çalışılan platforma göre uygun yerel backend adresini seçer:
  /// - `--dart-define=API_BASE_URL=...` verildiyse her zaman o adres kullanılır.
  /// - Web (Chrome/Edge) veya masaüstünde: `http://127.0.0.1:8000`
  /// - Android emülatöründe: `http://10.0.2.2:8000`
  static String get apiBaseUrl => resolveApiBaseUrl(
    overrideUrl: _definedApiBaseUrl,
    isWeb: kIsWeb,
    platform: defaultTargetPlatform,
  );

  @visibleForTesting
  static String resolveApiBaseUrl({
    String overrideUrl = '',
    required bool isWeb,
    required TargetPlatform platform,
  }) {
    if (overrideUrl.isNotEmpty) {
      return overrideUrl;
    }
    if (isWeb || platform != TargetPlatform.android) {
      return 'http://127.0.0.1:8000';
    }
    return 'http://10.0.2.2:8000';
  }
}
