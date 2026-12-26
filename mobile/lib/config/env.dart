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
  static const String supabaseUrl = String.fromEnvironment('SUPABASE_URL');
  static const String supabasePublishableKey = String.fromEnvironment(
    'SUPABASE_PUBLISHABLE_KEY',
  );
  static const String revenueCatAppleApiKey = String.fromEnvironment(
    'REVENUECAT_APPLE_API_KEY',
  );
  static const String privacyPolicyUrl = String.fromEnvironment(
    'PRIVACY_POLICY_URL',
    defaultValue: 'https://septfore.github.io/FoodLens/legal/privacy.html',
  );
  static const String termsOfUseUrl = String.fromEnvironment(
    'TERMS_OF_USE_URL',
    defaultValue: 'https://septfore.github.io/FoodLens/legal/terms.html',
  );

  static bool get isSupabaseAuthConfigured =>
      supabaseUrl.trim().isNotEmpty && supabasePublishableKey.trim().isNotEmpty;

  /// Çalışılan platforma göre uygun backend adresini seçer:
  /// - `--dart-define=API_BASE_URL=https://...run.app` verildiyse her zaman o adres kullanılır.
  /// - Web (Chrome/Edge) veya masaüstünde / iOS simülatöründe: `http://127.0.0.1:8000`
  /// - Android emülatöründe: `http://10.0.2.2:8000`
  static String get apiBaseUrl => resolveApiBaseUrl(
    overrideUrl: _definedApiBaseUrl,
    isWeb: kIsWeb,
    platform: defaultTargetPlatform,
  );

  /// Canlı HTTPS backend (Cloud Run vb.) kullanılıp kullanılmadığını bildirir.
  static bool get isHttpsRemote =>
      apiBaseUrl.toLowerCase().startsWith('https://');

  @visibleForTesting
  static String resolveApiBaseUrl({
    String overrideUrl = '',
    required bool isWeb,
    required TargetPlatform platform,
  }) {
    final cleaned = overrideUrl.trim().replaceFirst(RegExp(r'/+$'), '');
    if (cleaned.isNotEmpty) {
      return cleaned;
    }
    if (isWeb || platform != TargetPlatform.android) {
      return 'http://127.0.0.1:8000';
    }
    return 'http://10.0.2.2:8000';
  }
}
