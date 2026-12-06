import 'package:flutter/foundation.dart';

/// Ortam ayarlarını derleme parametrelerinden (`--dart-define` veya
/// `--dart-define-from-file=dart_defines.json`) okur.
///
/// Gizli API anahtarları (`SUPABASE_SECRET_KEY`, `GEMINI_API_KEY` vb.) asla
/// mobil uygulamaya konmaz. Burada yalnızca genel (public) istemci bilgileri
/// bulunur.
class AppEnv {
  AppEnv._();

  static const String _definedApiBaseUrl = String.fromEnvironment(
    'API_BASE_URL',
  );

  static const String supabaseUrl = String.fromEnvironment('SUPABASE_URL');

  static const String _publishableKey = String.fromEnvironment(
    'SUPABASE_PUBLISHABLE_KEY',
  );

  static const String _legacyAnonKey = String.fromEnvironment(
    'SUPABASE_ANON_KEY',
  );

  static String get supabasePublishableKey =>
      _publishableKey.isNotEmpty ? _publishableKey : _legacyAnonKey;

  static bool get isSupabaseConfigured =>
      supabaseUrl.isNotEmpty && supabasePublishableKey.isNotEmpty;

  /// Çalışılan platforma göre uygun yerel backend adresini seçer.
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
