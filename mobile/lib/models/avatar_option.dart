import 'dart:convert';
import 'dart:typed_data';

import 'package:flutter/material.dart';

/// Kullanıcının ilk kurulumda ve profilde seçebileceği hazır avatar seçeneği.
///
/// İsteğe bağlı olarak galeriden seçilen yerel profil fotoğrafı da
/// (`ProfileAvatar.customPhotoBase64`) tamamen cihaz içinde desteklenir.
class AvatarOption {
  const AvatarOption({
    required this.id,
    required this.labelTr,
    required this.icon,
    required this.backgroundColor,
    required this.foregroundColor,
  });

  final String id;
  final String labelTr;
  final IconData icon;
  final Color backgroundColor;
  final Color foregroundColor;

  static const List<AvatarOption> presets = [
    AvatarOption(
      id: 'leaf',
      labelTr: 'Yaprak',
      icon: Icons.eco_outlined,
      backgroundColor: Color(0xFFD8F3DC),
      foregroundColor: Color(0xFF1B4332),
    ),
    AvatarOption(
      id: 'nutrition',
      labelTr: 'Meyve',
      icon: Icons.local_florist_outlined,
      backgroundColor: Color(0xFFFFE5D9),
      foregroundColor: Color(0xFF9D4EDD),
    ),
    AvatarOption(
      id: 'spark',
      labelTr: 'Güneş',
      icon: Icons.wb_sunny_outlined,
      backgroundColor: Color(0xFFFFF3B0),
      foregroundColor: Color(0xFF9A4D00),
    ),
    AvatarOption(
      id: 'water',
      labelTr: 'Damla',
      icon: Icons.water_drop_outlined,
      backgroundColor: Color(0xFFDCEEFB),
      foregroundColor: Color(0xFF1D4E89),
    ),
    AvatarOption(
      id: 'heart',
      labelTr: 'Sağlık',
      icon: Icons.favorite_outline,
      backgroundColor: Color(0xFFFDE2E4),
      foregroundColor: Color(0xFFAD2831),
    ),
    AvatarOption(
      id: 'smile',
      labelTr: 'Gülümse',
      icon: Icons.sentiment_satisfied_alt_outlined,
      backgroundColor: Color(0xFFE9ECEF),
      foregroundColor: Color(0xFF343A40),
    ),
    AvatarOption(
      id: 'bowl',
      labelTr: 'Mutfak',
      icon: Icons.ramen_dining_outlined,
      backgroundColor: Color(0xFFE0FBFC),
      foregroundColor: Color(0xFF005F73),
    ),
    AvatarOption(
      id: 'star',
      labelTr: 'Yıldız',
      icon: Icons.auto_awesome_outlined,
      backgroundColor: Color(0xFFEDE7F6),
      foregroundColor: Color(0xFF4527A0),
    ),
  ];

  static AvatarOption byId(String id) {
    for (final option in presets) {
      if (option.id == id) return option;
    }
    return presets.first;
  }
}

/// Seçili avatarı veya cihazdaki özel profil fotoğrafını yuvarlak olarak çizen
/// ortak widget.
class ProfileAvatar extends StatelessWidget {
  const ProfileAvatar({
    super.key,
    required this.avatarId,
    this.customPhotoBase64,
    this.radius = 24,
    this.selected = false,
  });

  final String avatarId;
  final String? customPhotoBase64;
  final double radius;
  final bool selected;

  Uint8List? _decodePhotoBytes() {
    final raw = customPhotoBase64;
    if (raw == null || raw.isEmpty) return null;
    try {
      final bytes = base64Decode(raw);
      return bytes.isEmpty ? null : bytes;
    } catch (_) {
      return null;
    }
  }

  @override
  Widget build(BuildContext context) {
    final option = AvatarOption.byId(avatarId);
    final theme = Theme.of(context);
    final photoBytes = _decodePhotoBytes();

    return Container(
      decoration: BoxDecoration(
        shape: BoxShape.circle,
        border: selected
            ? Border.all(color: theme.colorScheme.primary, width: 3)
            : Border.all(color: Colors.transparent, width: 3),
      ),
      child: CircleAvatar(
        radius: radius,
        backgroundColor: option.backgroundColor,
        backgroundImage: photoBytes != null ? MemoryImage(photoBytes) : null,
        child: photoBytes == null
            ? Icon(
                option.icon,
                size: radius * 1.05,
                color: option.foregroundColor,
              )
            : null,
      ),
    );
  }
}
