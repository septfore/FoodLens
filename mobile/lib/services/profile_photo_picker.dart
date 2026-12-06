import 'dart:convert';

import 'package:flutter/services.dart';
import 'package:image_picker/image_picker.dart';

/// Kullanıcının galeriden yerel profil fotoğrafı seçmesini sağlayan yardımcı.
///
/// Seçilen görsel `image_picker` ile küçük boyuta (en fazla 256×256) indirgenir
/// ve yalnızca bu cihazdaki `SharedPreferences` içinde Base64 olarak saklanır;
/// hiçbir sunucuya gönderilmez.
class ProfilePhotoPicker {
  ProfilePhotoPicker({ImagePicker? picker}) : _picker = picker ?? ImagePicker();

  final ImagePicker _picker;

  /// Yerel profil depolamasını şişirmemek için üst sınır (512 KB).
  static const int maxBytes = 512 * 1024;

  /// Galeriden bir fotoğraf seçip Base64 metni döner; iptal edilirse `null`.
  Future<String?> pickAsBase64() async {
    XFile? picked;
    try {
      picked = await _picker.pickImage(
        source: ImageSource.gallery,
        maxWidth: 256,
        maxHeight: 256,
        imageQuality: 75,
        requestFullMetadata: false,
      );
    } on PlatformException catch (e) {
      if (e.code.toLowerCase().contains('denied')) {
        throw const ProfilePhotoException(
          'Galeri izni verilmedi. Ayarlardan izin verip tekrar deneyebilirsiniz.',
        );
      }
      throw const ProfilePhotoException('Galeriden fotoğraf seçilemedi.');
    } catch (_) {
      throw const ProfilePhotoException('Galeriden fotoğraf seçilemedi.');
    }

    if (picked == null) return null;

    final bytes = await picked.readAsBytes();
    if (bytes.isEmpty) {
      throw const ProfilePhotoException('Seçilen fotoğraf okunamadı.');
    }
    if (bytes.length > maxBytes) {
      throw const ProfilePhotoException(
        'Seçilen görsel çok büyük. Lütfen daha küçük bir fotoğraf seçin.',
      );
    }
    return base64Encode(bytes);
  }
}

class ProfilePhotoException implements Exception {
  const ProfilePhotoException(this.message);

  final String message;

  @override
  String toString() => message;
}
