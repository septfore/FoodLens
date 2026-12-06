import 'package:flutter/material.dart';

import '../core/widgets/error_view.dart';
import '../features/analysis/analysis_screen.dart';
import '../features/label_input/label_input_screen.dart';
import '../features/scan/scan_screen.dart';
import '../features/shell/app_shell_screen.dart';
import '../models/analysis_result.dart';

/// Uygulamadaki tüm ekran yollarını tek yerde sabit olarak tanımlar.
class AppRoutes {
  AppRoutes._();

  static const String home = '/';
  static const String scan = '/scan';
  static const String labelInput = '/label-input';
  static const String analysis = '/analysis';
}

/// İsimli rota geçişlerini yöneten merkezi yönlendirici.
///
/// Neden Flutter'ın yerleşik `Navigator` + `onGenerateRoute` yapısını seçtik?
/// Uygulamamız yalnızca Android üzerinde çalışacak ve sade bir ekran yapısına
/// sahip. Ekstra üçüncü parti paket eklemeden temiz, anlaşılır ve test
/// edilebilir bir yönlendirme sağlar.
class AppRouter {
  AppRouter._();

  static Route<dynamic> onGenerateRoute(RouteSettings settings) {
    switch (settings.name) {
      case AppRoutes.home:
        return MaterialPageRoute<void>(
          settings: settings,
          builder: (_) => const AppShellScreen(),
        );

      case AppRoutes.scan:
        return MaterialPageRoute<void>(
          settings: settings,
          builder: (_) => const ScanScreen(),
        );

      case AppRoutes.labelInput:
        final startInPhotoMode =
            settings.arguments is bool ? settings.arguments! as bool : false;
        return MaterialPageRoute<void>(
          settings: settings,
          builder: (_) => LabelInputScreen(startInPhotoMode: startInPhotoMode),
        );

      case AppRoutes.analysis:
        if (settings.arguments is AnalysisResult) {
          final analysis = settings.arguments! as AnalysisResult;
          return MaterialPageRoute<void>(
            settings: settings,
            builder: (_) => AnalysisScreen(analysis: analysis),
          );
        }
        return _notFoundRoute(
          settings,
          'Analiz sonucu yüklenemedi (eksik parametre).',
        );

      default:
        return _notFoundRoute(
          settings,
          'İstenen sayfa bulunamadı: ${settings.name}',
        );
    }
  }

  static Route<void> _notFoundRoute(RouteSettings settings, String message) {
    return MaterialPageRoute<void>(
      settings: settings,
      builder: (context) => Scaffold(
        appBar: AppBar(title: const Text('Sayfa Bulunamadı')),
        body: ErrorView(
          title: 'Sayfa açılamadı',
          message: message,
          retryLabel: 'Ana Sayfaya Dön',
          onRetry: () => Navigator.of(context).popUntil((r) => r.isFirst),
        ),
      ),
    );
  }
}
