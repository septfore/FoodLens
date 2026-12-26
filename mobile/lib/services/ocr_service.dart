import 'package:flutter/services.dart';
import 'package:image_picker/image_picker.dart';

import 'ocr_engine_stub.dart' if (dart.library.io) 'ocr_engine_mobile.dart';
import 'ocr_text_cleaner.dart';

/// Etiket görüntüsünün nereden alınacağını belirtir.
enum OcrSource {
  camera,
  gallery,
}

/// Kamera veya galeriden seçilen ham etiket fotoğrafı (kırpma / Vision OCR için).
class PickedLabelPhoto {
  const PickedLabelPhoto({
    required this.bytes,
    required this.source,
    this.mimeType = 'image/jpeg',
  });

  final Uint8List bytes;
  final OcrSource source;
  final String mimeType;
}

/// OCR işlemi başarıyla tamamlandığında ekrana döndürülen sonuç modeli.
class OcrCaptureResult {
  const OcrCaptureResult({
    required this.source,
    required this.cleaned,
    this.previewBytes,
  });

  final OcrSource source;
  final OcrCleanedText cleaned;

  /// Kullanıcının okunan metni fotoğrafla karşılaştırabilmesi için geçici bellek
  /// içi önizleme verisi (hiçbir sunucuya gönderilmez).
  final Uint8List? previewBytes;

  bool get hasReadableText => !cleaned.isEmpty;
}

/// Kullanıcıya doğrudan gösterilebilir Türkçe OCR hatası.
class OcrException implements Exception {
  const OcrException(this.message);

  final String message;

  @override
  String toString() => message;
}

/// Cihaz içi OCR ve etiket fotoğrafı yakalama servisi soyut arayüzü.
abstract class OcrService {
  /// Mevcut cihazda (Android/iOS) ML Kit OCR destekleniyor mu?
  bool get isSupported;

  /// Kamera veya galeriden görsel seçip kırpmaya hazır ham byte dizisi döner.
  Future<PickedLabelPhoto?> pickPhoto(OcrSource source);

  /// Kırpılmış görsel byte dizisini cihaz içi ML Kit ile metne çevirir.
  Future<OcrCaptureResult> recognizeBytes(
    Uint8List imageBytes, {
    required OcrSource source,
  });

  /// Kamera veya galeriden görsel seçip cihaz içinde metne çevirir.
  ///
  /// Kullanıcı seçimi iptal ederse `null` döner.
  Future<OcrCaptureResult?> captureAndRecognize(OcrSource source);

  void dispose();
}

/// `image_picker` + cihaz içi `google_mlkit_text_recognition` uygulayan gerçek
/// servis.
class MlKitOcrService implements OcrService {
  MlKitOcrService({
    ImagePicker? picker,
    PlatformOcrEngine? engine,
  }) : _picker = picker ?? ImagePicker(),
       _engine = engine ?? PlatformOcrEngine();

  final ImagePicker _picker;
  final PlatformOcrEngine _engine;

  @override
  bool get isSupported => _engine.isSupported;

  @override
  Future<PickedLabelPhoto?> pickPhoto(OcrSource source) async {
    XFile? picked;
    try {
      picked = await _picker.pickImage(
        source: source == OcrSource.camera
            ? ImageSource.camera
            : ImageSource.gallery,
        maxWidth: 2200,
        maxHeight: 2200,
        imageQuality: 92,
        requestFullMetadata: false,
      );
    } on PlatformException catch (e) {
      throw OcrException(_friendlyPickerError(e, source));
    } catch (_) {
      throw const OcrException(
        'Görsel seçilirken beklenmeyen bir sorun oluştu. Lütfen tekrar deneyin.',
      );
    }

    if (picked == null) return null;

    try {
      final bytes = await picked.readAsBytes();
      final lowerPath = picked.path.toLowerCase();
      final mime = lowerPath.endsWith('.png')
          ? 'image/png'
          : lowerPath.endsWith('.webp')
          ? 'image/webp'
          : 'image/jpeg';
      return PickedLabelPhoto(bytes: bytes, source: source, mimeType: mime);
    } catch (_) {
      throw const OcrException(
        'Seçilen görsel okunamadı. Lütfen başka bir fotoğraf deneyin.',
      );
    }
  }

  @override
  Future<OcrCaptureResult> recognizeBytes(
    Uint8List imageBytes, {
    required OcrSource source,
  }) async {
    if (!isSupported) {
      throw const OcrException(
        'Cihaz içi OCR yalnızca Android/iOS cihazlarda çalışır.',
      );
    }
    try {
      final rawText = await _engine.recognizeTextFromBytes(imageBytes);
      final cleaned = OcrTextCleaner.clean(rawText);
      return OcrCaptureResult(
        source: source,
        cleaned: cleaned,
        previewBytes: imageBytes,
      );
    } on UnsupportedError {
      throw const OcrException(
        'Bu platformda cihaz içi ML Kit OCR desteklenmiyor.',
      );
    } on PlatformException {
      throw const OcrException(
        'Etiket metni okunamadı. Fotoğrafın net ve iyi aydınlatılmış olduğundan '
        'emin olup tekrar deneyin.',
      );
    } catch (_) {
      throw const OcrException(
        'Metin tanıma sırasında beklenmeyen bir hata oluştu.',
      );
    }
  }

  @override
  Future<OcrCaptureResult?> captureAndRecognize(OcrSource source) async {
    if (!isSupported) {
      throw const OcrException(
        'Cihaz içi OCR yalnızca Android/iOS cihazlarda çalışır. '
        'Web veya masaüstünde içerik metnini aşağıya yapıştırabilir ya da '
        'örnek etiketleri kullanabilirsiniz.',
      );
    }

    XFile? picked;
    try {
      picked = await _picker.pickImage(
        source: source == OcrSource.camera
            ? ImageSource.camera
            : ImageSource.gallery,
        maxWidth: 2000,
        maxHeight: 2000,
        imageQuality: 88,
        requestFullMetadata: false,
      );
    } on PlatformException catch (e) {
      throw OcrException(_friendlyPickerError(e, source));
    } catch (_) {
      throw const OcrException(
        'Görsel seçilirken beklenmeyen bir sorun oluştu. Lütfen tekrar deneyin.',
      );
    }

    if (picked == null) {
      return null;
    }

    Uint8List? previewBytes;
    try {
      previewBytes = await picked.readAsBytes();
    } catch (_) {
      previewBytes = null;
    }

    try {
      final rawText = await _engine.recognizeTextFromPath(picked.path);
      final cleaned = OcrTextCleaner.clean(rawText);
      return OcrCaptureResult(
        source: source,
        cleaned: cleaned,
        previewBytes: previewBytes,
      );
    } on UnsupportedError {
      throw const OcrException(
        'Bu platformda cihaz içi ML Kit OCR desteklenmiyor.',
      );
    } on PlatformException {
      throw const OcrException(
        'Etiket metni okunamadı. Fotoğrafın net ve iyi aydınlatılmış olduğundan '
        'emin olup tekrar deneyin.',
      );
    } catch (_) {
      throw const OcrException(
        'Metin tanıma sırasında beklenmeyen bir hata oluştu. Metni manuel '
        'girebilir veya tekrar fotoğraf çekebilirsiniz.',
      );
    }
  }

  String _friendlyPickerError(PlatformException e, OcrSource source) {
    final code = e.code.toLowerCase();
    if (code.contains('camera') && code.contains('denied')) {
      return 'Kamera izni verilmedi. Uygulama ayarlarından kamera iznini '
          'açabilir veya galeriden fotoğraf seçebilirsiniz.';
    }
    if (code.contains('photo') && code.contains('denied')) {
      return 'Galeri erişim izni verilmedi. Ayarlardan fotoğraf iznini açıp '
          'tekrar deneyebilirsiniz.';
    }
    if (source == OcrSource.camera && code.contains('no_available_camera')) {
      return 'Bu cihazda kullanılabilir kamera bulunamadı. Galeriden etiket '
          'fotoğrafı seçebilirsiniz.';
    }
    return source == OcrSource.camera
        ? 'Kamera açılamadı. Galeriden fotoğraf seçebilir veya metni manuel girebilirsiniz.'
        : 'Galeriden fotoğraf alınamadı. Lütfen tekrar deneyin.';
  }

  @override
  void dispose() {
    _engine.dispose();
  }
}
