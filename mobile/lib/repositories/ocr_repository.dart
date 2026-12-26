import 'dart:convert';
import 'dart:typed_data';

import '../core/api_client.dart';
import '../models/ocr_extract_result.dart';

/// Kırpılmış paket fotoğrafından yüksek doğruluklu etiket ve besin tablosu
/// okuma (`POST /v1/ocr/extract`) repository'si.
class OcrRepository {
  const OcrRepository(this._apiClient);

  final ApiClient _apiClient;

  /// Fotoğrafı Gemini Vision ucuna gönderir (kişisel kısıtlamalar gönderilmez).
  Future<VisionOcrResult> extractLabel({
    required Uint8List imageBytes,
    String mimeType = 'image/png',
    String mode = 'full_label',
  }) async {
    final json = await _apiClient.postJson(
      '/v1/ocr/extract',
      body: {
        'image_base64': base64Encode(imageBytes),
        'mime_type': mimeType,
        'mode': mode,
      },
    );
    return VisionOcrResult.fromJson(json).copyWithPreview(imageBytes);
  }
}
