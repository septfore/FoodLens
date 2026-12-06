/// Web veya `dart:io` desteklemeyen platformlar için ML Kit OCR yedek (stub)
/// motoru.
///
/// Koşullu import sayesinde `google_mlkit_text_recognition` paketi yalnızca
/// Android/iOS (ve VM) derlemelerine dahil edilir; Chrome/Web derlemesi hata
/// vermeden çalışır.
class PlatformOcrEngine {
  bool get isSupported => false;

  Future<String> recognizeTextFromPath(String filePath) async {
    throw UnsupportedError(
      'Cihaz içi Google ML Kit OCR yalnızca Android ve iOS cihazlarda çalışır.',
    );
  }

  void dispose() {}
}
