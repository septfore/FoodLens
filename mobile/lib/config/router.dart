import 'package:flutter/material.dart';

import '../core/widgets/error_view.dart';
import '../features/alternatives/alternatives_screen.dart';
import '../features/analysis/analysis_screen.dart';
import '../features/compare/compare_products_screen.dart';
import '../features/label_input/label_input_screen.dart';
import '../features/product/contribute_product_screen.dart';
import '../features/product/product_detail_screen.dart';
import '../features/scan/scan_screen.dart';
import '../features/shell/app_root_gate.dart';
import '../features/subscription/legal_document_screen.dart';
import '../features/subscription/paywall_screen.dart';
import '../models/analysis_result.dart';
import '../models/product.dart';

/// Uygulamadaki tüm ekran yollarını tek yerde sabit olarak tanımlar.
class AppRoutes {
  AppRoutes._();

  static const String home = '/';
  static const String scan = '/scan';
  static const String productDetail = '/product';
  static const String labelInput = '/label-input';
  static const String analysis = '/analysis';
  static const String alternatives = '/alternatives';
  static const String compare = '/compare';
  static const String contributeProduct = '/contribute-product';
  static const String paywall = '/paywall';
  static const String legalDocument = '/legal';
}

/// İsimli rota geçişlerini yöneten merkezi yönlendirici.
class AppRouter {
  AppRouter._();

  static Route<dynamic> onGenerateRoute(RouteSettings settings) {
    switch (settings.name) {
      case AppRoutes.home:
        return MaterialPageRoute<void>(
          settings: settings,
          builder: (_) => const AppRootGate(),
        );

      case AppRoutes.scan:
        return MaterialPageRoute<void>(
          settings: settings,
          builder: (_) => const ScanScreen(),
        );

      case AppRoutes.productDetail:
        if (settings.arguments is Product) {
          final product = settings.arguments! as Product;
          return MaterialPageRoute<void>(
            settings: settings,
            builder: (_) => ProductDetailScreen(product: product),
          );
        }
        return _notFoundRoute(
          settings,
          'Ürün bilgisi yüklenemedi (eksik parametre).',
        );

      case AppRoutes.labelInput:
        final args = settings.arguments;
        if (args is LabelInputArgs) {
          return MaterialPageRoute<void>(
            settings: settings,
            builder: (_) => LabelInputScreen(
              startInPhotoMode: args.startInPhotoMode,
              initialBarcode: args.initialBarcode,
              initialProductName: args.initialProductName,
            ),
          );
        }
        final startInPhotoMode = args is bool ? args : false;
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

      case AppRoutes.alternatives:
        final args = settings.arguments is AlternativesArgs
            ? settings.arguments! as AlternativesArgs
            : const AlternativesArgs();
        return MaterialPageRoute<void>(
          settings: settings,
          builder: (_) => AlternativesScreen(args: args),
        );

      case AppRoutes.compare:
        final args = settings.arguments is CompareProductsArgs
            ? settings.arguments! as CompareProductsArgs
            : null;
        return MaterialPageRoute<void>(
          settings: settings,
          builder: (_) => CompareProductsScreen(args: args),
        );

      case AppRoutes.contributeProduct:
        final args = settings.arguments is ContributeProductArgs
            ? settings.arguments! as ContributeProductArgs
            : null;
        return MaterialPageRoute<bool?>(
          settings: settings,
          builder: (_) => ContributeProductScreen(args: args),
        );

      case AppRoutes.paywall:
        final args = settings.arguments is PaywallArgs
            ? settings.arguments! as PaywallArgs
            : null;
        return MaterialPageRoute<void>(
          settings: settings,
          builder: (_) => PaywallScreen(args: args),
        );

      case AppRoutes.legalDocument:
        final args = settings.arguments is LegalDocumentArgs
            ? settings.arguments! as LegalDocumentArgs
            : const LegalDocumentArgs(type: LegalDocumentType.privacyPolicy);
        return MaterialPageRoute<void>(
          settings: settings,
          builder: (_) => LegalDocumentScreen(args: args),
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
