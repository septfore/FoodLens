/// Backend ile iletişim sırasında oluşabilecek hataların sınıflandırılmış hâli.
enum ApiErrorType {
  /// İnternet kapalı, sunucu kapalı veya adres erişilemez.
  network,

  /// Sunucu belirlenen sürede yanıt vermedi.
  timeout,

  /// 401 / 403 — oturum geçersiz veya yetki yok.
  unauthorized,

  /// 402 — haftalık ücretsiz akıllı kullanım kotası doldu (Paywall açılmalı).
  quotaExceeded,

  /// 404 — istenen kayıt veya uç nokta bulunamadı.
  notFound,

  /// 400 / 422 — gönderilen veri geçersiz.
  validation,

  /// 5xx — sunucu tarafında beklenmeyen hata.
  server,

  /// Sunucudan beklenen JSON biçimi dışında yanıt geldi.
  invalidResponse,

  /// Diğer durumlar.
  unknown,
}

/// Uygulama genelinde kullanılan standart API hatası.
///
/// Ham HTTP veya soket hataları doğrudan arayüze sızdırılmaz; `ApiClient`
/// tüm hataları kullanıcıya anlaşılır Türkçe mesaj içeren bu sınıfa çevirir.
class ApiException implements Exception {
  const ApiException({
    required this.type,
    required this.message,
    this.code,
    this.statusCode,
    this.suggestedAction,
  });

  final ApiErrorType type;
  final String message;
  final String? code;
  final int? statusCode;
  final String? suggestedAction;

  bool get isQuotaExceeded =>
      type == ApiErrorType.quotaExceeded ||
      statusCode == 402 ||
      code == 'WEEKLY_QUOTA_EXCEEDED' ||
      suggestedAction == 'OPEN_PAYWALL';

  @override
  String toString() =>
      'ApiException(type: $type, statusCode: $statusCode, code: $code, message: $message)';
}
