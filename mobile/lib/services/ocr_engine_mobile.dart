import 'dart:io';

import 'package:flutter/foundation.dart';
import 'package:google_mlkit_text_recognition/google_mlkit_text_recognition.dart';

/// Android ve iOS üzerinde cihaz içi (on-device) Google ML Kit metin tanıma
/// motoru.
///
/// Fotoğraf hiçbir harici sunucuya yüklenmez; Latin alfabesi (Türkçe dahil)
/// modeli doğrudan cihaz işlemcisinde çalıştırılır.
class PlatformOcrEngine {
  TextRecognizer? _recognizer;

  bool get isSupported =>
      !kIsWeb &&
      (defaultTargetPlatform == TargetPlatform.android ||
          defaultTargetPlatform == TargetPlatform.iOS);

  Future<String> recognizeTextFromPath(String filePath) async {
    if (!isSupported) {
      throw UnsupportedError(
        'Cihaz içi Google ML Kit OCR yalnızca Android ve iOS cihazlarda çalışır.',
      );
    }

    _recognizer ??= TextRecognizer(script: TextRecognitionScript.latin);
    final inputImage = InputImage.fromFilePath(filePath);
    final recognized = await _recognizer!.processImage(inputImage);
    return recognized.text;
  }

  /// Kırpılmış bellek içi görseli geçici dosyaya yazıp ML Kit ile okur ve
  /// işlem bitince geçici dosyayı derhal siler.
  Future<String> recognizeTextFromBytes(Uint8List bytes) async {
    if (!isSupported) {
      throw UnsupportedError(
        'Cihaz içi Google ML Kit OCR yalnızca Android ve iOS cihazlarda çalışır.',
      );
    }
    final tempFile = File(
      '${Directory.systemTemp.path}${Platform.pathSeparator}'
      'foodwise_crop_${DateTime.now().microsecondsSinceEpoch}.png',
    );
    try {
      await tempFile.writeAsBytes(bytes, flush: true);
      return await recognizeTextFromPath(tempFile.path);
    } finally {
      try {
        if (await tempFile.exists()) {
          await tempFile.delete();
        }
      } catch (_) {}
    }
  }

  void dispose() {
    _recognizer?.close();
    _recognizer = null;
  }
}
