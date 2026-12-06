import 'package:flutter/foundation.dart';

/// Ortam ayarlarını derleme parametrelerinden (`--dart-define`) okur.
///
/// Gizli API anahtarları (ör. Gemini, Supabase service_role) asla bu dosyaya
/// veya mobil uygulamaya konmaz. Burada yalnızca uygulamanın konuşacağı
/// backend adresi gibi genel ayarlar bulunur.
class AppEnv {
  AppEnv._();

  static const String _definedApiBaseUrl = String.fromEnvironment(
    'API_BASE_URL',
  );

  /// Çalışılan platforma göre uygun yerel backend adresini seçer:
  /// - `--dart-define=API_BASE_URL=...` verildiyse her zaman o adres kullanılır.
  /// - Web (Chrome/Edge) veya masaüstünde: `http://127.0.0.1:8000`
  /// - Android emülatöründe: `http://10.0.2.2:8000` (`10.0.2.2`, emülatörden
  ///   geliştirme bilgisayarının `127.0.0.1` adresine açılan köprüdür)
  ///
  /// Gerçek bir Android telefonda test etmek istersen bilgisayarının Wi-Fi IP
  /// adresiyle çalıştırabilirsin:
  /// `flutter run --dart-define=API_BASE_URL=http://192.168.1.25:8000`
  static String get apiBaseUrl => resolveApiBaseUrl(
    overrideUrl: _definedApiBaseUrl,
    isWeb: kIsWeb,
    platform: defaultTargetPlatform,
  );

  /// Test edilebilir adres çözümleyici.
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
