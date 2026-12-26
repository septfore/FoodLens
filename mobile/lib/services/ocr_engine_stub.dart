import 'dart:typed_data';

/// Web veya `dart:io` desteklemeyen platformlar için ML Kit OCR yedek (stub)
/// motoru.
class PlatformOcrEngine {
  bool get isSupported => false;

  Future<String> recognizeTextFromPath(String filePath) async {
    throw UnsupportedError(
      'Cihaz içi Google ML Kit OCR yalnızca Android ve iOS cihazlarda çalışır.',
    );
  }

  Future<String> recognizeTextFromBytes(Uint8List bytes) async {
    throw UnsupportedError(
      'Cihaz içi Google ML Kit OCR yalnızca Android ve iOS cihazlarda çalışır.',
    );
  }

  void dispose() {}
}
