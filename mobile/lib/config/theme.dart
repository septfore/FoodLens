import 'package:flutter/material.dart';

import '../models/enums.dart';

/// FoodLens — Midnight Health tasarım sistemi (Dark Mode öncelikli + Light Mode).
///
/// Renk paleti:
/// - Ana arka plan: `#111827` (Midnight)
/// - Kart / yüzey:  `#1F2937` (Surface)
/// - Ana vurgu:     `#5EEAD4` (Mint)
/// - Başlık metni:  `#F9FAFB` (Soft White)
/// - İkincil metin: `#9CA3AF` (Gray)
/// - Uygun:         `#34D399` (Green — kesin "güvenli" garantisi iddia etmez)
/// - Dikkat/Belirsiz: `#FBBF24` (Amber)
/// - Alerjen var:   `#FB7185` (Coral Red)
class AppTheme {
  AppTheme._();

  // Midnight Health Dark Palette
  static const Color midnightBg = Color(0xFF111827);
  static const Color midnightSurface = Color(0xFF1F2937);
  static const Color midnightSurfaceAlt = Color(0xFF172133);
  static const Color midnightBorder = Color(0xFF2D3748);
  static const Color mintAccent = Color(0xFF5EEAD4);
  static const Color mintDeep = Color(0xFF14B8A6);
  static const Color mintInk = Color(0xFF0B1220);
  static const Color softWhite = Color(0xFFF9FAFB);
  static const Color coolGray = Color(0xFF9CA3AF);

  static const Color statusGreen = Color(0xFF34D399);
  static const Color statusAmber = Color(0xFFFBBF24);
  static const Color statusCoral = Color(0xFFFB7185);

  // Light Mode Counterpart (Apple Health inspired)
  static const Color lightBg = Color(0xFFF8FAFC);
  static const Color lightSurface = Color(0xFFFFFFFF);
  static const Color lightSurfaceAlt = Color(0xFFF1F5F9);
  static const Color lightBorder = Color(0xFFE2E8F0);
  static const Color lightMint = Color(0xFF0D9488);
  static const Color lightInk = Color(0xFF0F172A);
  static const Color lightMuted = Color(0xFF64748B);
  static const Color lightGreen = Color(0xFF059669);
  static const Color lightAmber = Color(0xFFD97706);
  static const Color lightCoral = Color(0xFFE11D48);

  // Mevcut bileşenlerle geriye dönük uyumlu sabit takma adlar
  static const Color brandPrimary = lightMint;
  static const Color brandPrimaryLight = mintDeep;
  static const Color brandPrimaryDark = Color(0xFF0F766E);
  static const Color brandPrimarySoft = Color(0xFFCCFBF1);
  static const Color brandAccentGold = statusAmber;
  static const Color brandAccentGoldSoft = Color(0xFFFEF3C7);
  static const Color canvasBackground = midnightBg;
  static const Color cardSurface = midnightSurface;
  static const Color subtleSurface = midnightSurfaceAlt;
  static const Color cardBorder = midnightBorder;
  static const Color inkPrimary = softWhite;
  static const Color inkMuted = coolGray;

  static const Color conflictForeground = statusCoral;
  static const Color conflictBackground = Color(0x26FB7185);
  static const Color traceForeground = statusAmber;
  static const Color traceBackground = Color(0x24FBBF24);
  static const Color uncertainForeground = statusAmber;
  static const Color uncertainBackground = Color(0x24FBBF24);
  static const Color noConflictForeground = statusGreen;
  static const Color noConflictBackground = Color(0x2134D399);

  static const List<String> _fontFallback = <String>[
    'SF Pro Display',
    'SF Pro Text',
    'Roboto',
    'sans-serif',
  ];

  /// Temaya göre yüksek kontrastlı durum renklerini (ön plan, zemin, kenarlık) döner.
  static ({Color foreground, Color background, Color border}) statusColors(
    Brightness brightness,
    AnalysisStatus status,
  ) {
    final isDark = brightness == Brightness.dark;
    return switch (status) {
      AnalysisStatus.conflict => (
        foreground: isDark ? statusCoral : lightCoral,
        background: isDark
            ? statusCoral.withValues(alpha: 0.14)
            : const Color(0xFFFFF1F2),
        border: (isDark ? statusCoral : lightCoral).withValues(alpha: 0.35),
      ),
      AnalysisStatus.traceWarning || AnalysisStatus.uncertain => (
        foreground: isDark ? statusAmber : lightAmber,
        background: isDark
            ? statusAmber.withValues(alpha: 0.14)
            : const Color(0xFFFFFBEB),
        border: (isDark ? statusAmber : lightAmber).withValues(alpha: 0.35),
      ),
      AnalysisStatus.noConflictFound => (
        foreground: isDark ? statusGreen : lightGreen,
        background: isDark
            ? statusGreen.withValues(alpha: 0.13)
            : const Color(0xFFECFDF5),
        border: (isDark ? statusGreen : lightGreen).withValues(alpha: 0.35),
      ),
    };
  }

  static Color accentFor(BuildContext context) =>
      Theme.of(context).brightness == Brightness.dark ? mintAccent : lightMint;

  static Color warningFor(BuildContext context) =>
      Theme.of(context).brightness == Brightness.dark ? statusAmber : lightAmber;

  static Color successFor(BuildContext context) =>
      Theme.of(context).brightness == Brightness.dark ? statusGreen : lightGreen;

  static Color dangerFor(BuildContext context) =>
      Theme.of(context).brightness == Brightness.dark ? statusCoral : lightCoral;

  static TextTheme _buildTextTheme(TextTheme base, Color primary, Color muted) {
    TextStyle? style(
      TextStyle? s, {
      required double size,
      required FontWeight weight,
      required Color color,
      double? letterSpacing,
      double? height,
    }) {
      return (s ?? const TextStyle()).copyWith(
        fontFamily: 'Inter',
        fontFamilyFallback: _fontFallback,
        fontSize: size,
        fontWeight: weight,
        color: color,
        letterSpacing: letterSpacing,
        height: height,
      );
    }

    return base.copyWith(
      headlineLarge: style(
        base.headlineLarge,
        size: 30,
        weight: FontWeight.w700,
        color: primary,
        letterSpacing: -0.5,
        height: 1.2,
      ),
      headlineMedium: style(
        base.headlineMedium,
        size: 28,
        weight: FontWeight.w700,
        color: primary,
        letterSpacing: -0.45,
        height: 1.22,
      ),
      headlineSmall: style(
        base.headlineSmall,
        size: 24,
        weight: FontWeight.w600,
        color: primary,
        letterSpacing: -0.35,
        height: 1.25,
      ),
      titleLarge: style(
        base.titleLarge,
        size: 22,
        weight: FontWeight.w600,
        color: primary,
        letterSpacing: -0.3,
        height: 1.28,
      ),
      titleMedium: style(
        base.titleMedium,
        size: 17,
        weight: FontWeight.w600,
        color: primary,
        letterSpacing: -0.15,
        height: 1.32,
      ),
      titleSmall: style(
        base.titleSmall,
        size: 16,
        weight: FontWeight.w600,
        color: primary,
        height: 1.35,
      ),
      bodyLarge: style(
        base.bodyLarge,
        size: 16,
        weight: FontWeight.w400,
        color: primary,
        height: 1.48,
      ),
      bodyMedium: style(
        base.bodyMedium,
        size: 15,
        weight: FontWeight.w400,
        color: primary,
        height: 1.48,
      ),
      bodySmall: style(
        base.bodySmall,
        size: 13.5,
        weight: FontWeight.w400,
        color: muted,
        height: 1.42,
      ),
      labelLarge: style(
        base.labelLarge,
        size: 16,
        weight: FontWeight.w500,
        color: primary,
        letterSpacing: 0.05,
      ),
      labelMedium: style(
        base.labelMedium,
        size: 13,
        weight: FontWeight.w500,
        color: muted,
      ),
      labelSmall: style(
        base.labelSmall,
        size: 12,
        weight: FontWeight.w500,
        color: muted,
      ),
    );
  }

  static ThemeData get dark {
    final colorScheme = const ColorScheme.dark(
      primary: mintAccent,
      onPrimary: mintInk,
      primaryContainer: Color(0xFF134E4A),
      onPrimaryContainer: mintAccent,
      secondary: statusGreen,
      onSecondary: mintInk,
      secondaryContainer: Color(0xFF173A34),
      onSecondaryContainer: mintAccent,
      tertiary: statusAmber,
      onTertiary: mintInk,
      tertiaryContainer: Color(0xFF3A2D12),
      onTertiaryContainer: statusAmber,
      surface: midnightBg,
      surfaceContainerLowest: Color(0xFF0D1422),
      surfaceContainerLow: midnightSurface,
      surfaceContainer: midnightSurface,
      surfaceContainerHigh: Color(0xFF273449),
      surfaceContainerHighest: Color(0xFF334155),
      onSurface: softWhite,
      onSurfaceVariant: coolGray,
      outline: Color(0xFF475569),
      outlineVariant: midnightBorder,
      error: statusCoral,
      onError: mintInk,
      errorContainer: Color(0xFF451A24),
      onErrorContainer: Color(0xFFFFD5DC),
    );

    final baseText = ThemeData.dark(useMaterial3: true).textTheme;
    final textTheme = _buildTextTheme(baseText, softWhite, coolGray);

    return _buildTheme(
      brightness: Brightness.dark,
      colorScheme: colorScheme,
      textTheme: textTheme,
      bg: midnightBg,
      surface: midnightSurface,
      surfaceAlt: midnightSurfaceAlt,
      border: midnightBorder,
      accent: mintAccent,
      ink: softWhite,
      muted: coolGray,
    );
  }

  static ThemeData get light {
    final colorScheme = const ColorScheme.light(
      primary: lightMint,
      onPrimary: Colors.white,
      primaryContainer: Color(0xFFCCFBF1),
      onPrimaryContainer: Color(0xFF115E59),
      secondary: lightGreen,
      onSecondary: Colors.white,
      secondaryContainer: Color(0xFFD1FAE5),
      onSecondaryContainer: Color(0xFF065F46),
      tertiary: lightAmber,
      onTertiary: Colors.white,
      tertiaryContainer: Color(0xFFFEF3C7),
      onTertiaryContainer: Color(0xFF92400E),
      surface: lightBg,
      surfaceContainerLowest: lightSurface,
      surfaceContainerLow: lightSurface,
      surfaceContainer: lightSurfaceAlt,
      surfaceContainerHigh: Color(0xFFE2E8F0),
      surfaceContainerHighest: Color(0xFFE2E8F0),
      onSurface: lightInk,
      onSurfaceVariant: lightMuted,
      outline: Color(0xFFCBD5E1),
      outlineVariant: lightBorder,
      error: lightCoral,
      onError: Colors.white,
      errorContainer: Color(0xFFFFE4E6),
      onErrorContainer: Color(0xFF9F1239),
    );

    final baseText = ThemeData.light(useMaterial3: true).textTheme;
    final textTheme = _buildTextTheme(baseText, lightInk, lightMuted);

    return _buildTheme(
      brightness: Brightness.light,
      colorScheme: colorScheme,
      textTheme: textTheme,
      bg: lightBg,
      surface: lightSurface,
      surfaceAlt: lightSurfaceAlt,
      border: lightBorder,
      accent: lightMint,
      ink: lightInk,
      muted: lightMuted,
    );
  }

  static ThemeData _buildTheme({
    required Brightness brightness,
    required ColorScheme colorScheme,
    required TextTheme textTheme,
    required Color bg,
    required Color surface,
    required Color surfaceAlt,
    required Color border,
    required Color accent,
    required Color ink,
    required Color muted,
  }) {
    final isDark = brightness == Brightness.dark;
    return ThemeData(
      useMaterial3: true,
      brightness: brightness,
      fontFamily: 'Inter',
      fontFamilyFallback: _fontFallback,
      colorScheme: colorScheme,
      textTheme: textTheme,
      scaffoldBackgroundColor: bg,
      dividerTheme: DividerThemeData(color: border, thickness: 1, space: 1),
      appBarTheme: AppBarTheme(
        centerTitle: false,
        elevation: 0,
        scrolledUnderElevation: 0,
        backgroundColor: bg,
        surfaceTintColor: Colors.transparent,
        foregroundColor: ink,
        titleTextStyle: textTheme.titleLarge,
      ),
      cardTheme: CardThemeData(
        elevation: 0,
        margin: EdgeInsets.zero,
        color: surface,
        surfaceTintColor: Colors.transparent,
        shape: RoundedRectangleBorder(
          borderRadius: BorderRadius.circular(18),
          side: BorderSide(color: border),
        ),
      ),
      filledButtonTheme: FilledButtonThemeData(
        style: FilledButton.styleFrom(
          minimumSize: const Size(0, 52),
          shape: RoundedRectangleBorder(
            borderRadius: BorderRadius.circular(16),
          ),
          textStyle: const TextStyle(
            fontFamily: 'Inter',
            fontFamilyFallback: _fontFallback,
            fontSize: 16,
            fontWeight: FontWeight.w600,
          ),
        ),
      ),
      outlinedButtonTheme: OutlinedButtonThemeData(
        style: OutlinedButton.styleFrom(
          minimumSize: const Size(0, 50),
          side: BorderSide(color: border, width: 1.2),
          backgroundColor: surface,
          foregroundColor: ink,
          shape: RoundedRectangleBorder(
            borderRadius: BorderRadius.circular(16),
          ),
          textStyle: const TextStyle(
            fontFamily: 'Inter',
            fontFamilyFallback: _fontFallback,
            fontSize: 15,
            fontWeight: FontWeight.w500,
          ),
        ),
      ),
      textButtonTheme: TextButtonThemeData(
        style: TextButton.styleFrom(
          foregroundColor: accent,
          shape: RoundedRectangleBorder(
            borderRadius: BorderRadius.circular(12),
          ),
          textStyle: const TextStyle(
            fontFamily: 'Inter',
            fontFamilyFallback: _fontFallback,
            fontWeight: FontWeight.w600,
          ),
        ),
      ),
      chipTheme: ChipThemeData(
        backgroundColor: surfaceAlt,
        selectedColor: accent.withValues(alpha: isDark ? 0.18 : 0.14),
        side: BorderSide(color: border),
        shape: RoundedRectangleBorder(
          borderRadius: BorderRadius.circular(999),
        ),
        labelStyle: TextStyle(
          fontFamily: 'Inter',
          fontFamilyFallback: _fontFallback,
          color: ink,
          fontSize: 13,
          fontWeight: FontWeight.w500,
        ),
      ),
      inputDecorationTheme: InputDecorationTheme(
        filled: true,
        fillColor: surface,
        hintStyle: TextStyle(color: muted),
        labelStyle: TextStyle(color: muted),
        contentPadding: const EdgeInsets.symmetric(
          horizontal: 16,
          vertical: 15,
        ),
        border: OutlineInputBorder(
          borderRadius: BorderRadius.circular(16),
          borderSide: BorderSide(color: border),
        ),
        enabledBorder: OutlineInputBorder(
          borderRadius: BorderRadius.circular(16),
          borderSide: BorderSide(color: border),
        ),
        focusedBorder: OutlineInputBorder(
          borderRadius: BorderRadius.circular(16),
          borderSide: BorderSide(color: accent, width: 1.6),
        ),
      ),
      snackBarTheme: SnackBarThemeData(
        behavior: SnackBarBehavior.floating,
        backgroundColor: isDark ? const Color(0xFF273449) : lightInk,
        contentTextStyle: const TextStyle(color: softWhite),
        shape: RoundedRectangleBorder(
          borderRadius: BorderRadius.circular(14),
        ),
      ),
      navigationBarTheme: NavigationBarThemeData(
        backgroundColor: bg,
        surfaceTintColor: Colors.transparent,
        elevation: 0,
        height: 70,
        indicatorColor: accent.withValues(alpha: isDark ? 0.16 : 0.14),
        iconTheme: WidgetStateProperty.resolveWith((states) {
          final selected = states.contains(WidgetState.selected);
          return IconThemeData(
            color: selected ? accent : muted,
            size: 24,
          );
        }),
        labelTextStyle: WidgetStateProperty.resolveWith((states) {
          final selected = states.contains(WidgetState.selected);
          return TextStyle(
            fontFamily: 'Inter',
            fontFamilyFallback: _fontFallback,
            fontSize: 12,
            fontWeight: selected ? FontWeight.w600 : FontWeight.w500,
            color: selected ? accent : muted,
          );
        }),
        labelBehavior: NavigationDestinationLabelBehavior.alwaysShow,
      ),
      bottomSheetTheme: BottomSheetThemeData(
        backgroundColor: surface,
        surfaceTintColor: Colors.transparent,
        shape: const RoundedRectangleBorder(
          borderRadius: BorderRadius.vertical(top: Radius.circular(24)),
        ),
      ),
      dialogTheme: DialogThemeData(
        backgroundColor: surface,
        surfaceTintColor: Colors.transparent,
        shape: RoundedRectangleBorder(
          borderRadius: BorderRadius.circular(20),
        ),
      ),
    );
  }
}
