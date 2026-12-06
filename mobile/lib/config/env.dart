/// Ortam ayarlarını derleme parametrelerinden (`--dart-define`) okur.
///
/// Gizli API anahtarları (ör. Gemini, Supabase service_role) asla bu dosyaya
/// veya mobil uygulamaya konmaz. Burada yalnızca uygulamanın konuşacağı
/// backend adresi gibi genel ayarlar bulunur.
class AppEnv {
  AppEnv._();

  /// Android emülatöründe `10.0.2.2`, geliştirme bilgisayarının `127.0.0.1`
  /// (localhost) adresini gösterir.
  ///
  /// Gerçek bir Android telefonda test etmek istersen farklı bir adres
  /// verebilirsin:
  /// `flutter run --dart-define=API_BASE_URL=http://192.168.1.25:8000`
  static const String apiBaseUrl = String.fromEnvironment(
    'API_BASE_URL',
    defaultValue: 'http://10.0.2.2:8000',
  );
}
