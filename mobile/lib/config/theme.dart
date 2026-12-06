import 'package:flutter/material.dart';

/// Uygulamanın Material 3 temasını ve durum renklerini tek yerde toplar.
///
/// Renklerin ekrandan ekrana dağılmasını önlemek için tüm tema kuralları
/// burada tanımlanır.
class AppTheme {
  AppTheme._();

  // Ana marka rengi: sakin koyu yeşil-petrol tonu.
  static const Color _seedColor = Color(0xFF2E6F5E);

  // Analiz durumları için anlamlı renk çiftleri (ön plan + yumuşak arka plan).
  // ÖNEMLİ: "Çelişki bulunamadı" durumu bilinçli olarak parlak yeşil değildir;
  // çünkü etiket analizi kesin "güvenli" garantisi vermez.
  static const Color conflictForeground = Color(0xFFB3261E);
  static const Color conflictBackground = Color(0xFFFDECEB);

  static const Color traceForeground = Color(0xFF9A4D00);
  static const Color traceBackground = Color(0xFFFFF3E0);

  static const Color uncertainForeground = Color(0xFF525866);
  static const Color uncertainBackground = Color(0xFFECEFF4);

  static const Color noConflictForeground = Color(0xFF234E70);
  static const Color noConflictBackground = Color(0xFFEAF2F8);

  static ThemeData get light {
    final colorScheme = ColorScheme.fromSeed(
      seedColor: _seedColor,
      brightness: Brightness.light,
    );

    return ThemeData(
      useMaterial3: true,
      colorScheme: colorScheme,
      scaffoldBackgroundColor: colorScheme.surface,
      appBarTheme: AppBarTheme(
        centerTitle: false,
        elevation: 0,
        scrolledUnderElevation: 1,
        backgroundColor: colorScheme.surface,
        foregroundColor: colorScheme.onSurface,
      ),
      cardTheme: CardThemeData(
        elevation: 0,
        margin: EdgeInsets.zero,
        color: colorScheme.surfaceContainerLow,
        shape: RoundedRectangleBorder(
          borderRadius: BorderRadius.circular(16),
          side: BorderSide(color: colorScheme.outlineVariant),
        ),
      ),
      inputDecorationTheme: InputDecorationTheme(
        filled: true,
        fillColor: colorScheme.surfaceContainerLow,
        border: OutlineInputBorder(
          borderRadius: BorderRadius.circular(12),
        ),
      ),
      navigationBarTheme: NavigationBarThemeData(
        indicatorColor: colorScheme.secondaryContainer,
        labelBehavior: NavigationDestinationLabelBehavior.alwaysShow,
      ),
    );
  }
}
