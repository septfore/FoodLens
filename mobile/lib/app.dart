import 'package:flutter/material.dart';
import 'package:provider/provider.dart';

import 'config/env.dart';
import 'config/router.dart';
import 'config/theme.dart';
import 'core/api_client.dart';
import 'features/history/history_view_model.dart';
import 'features/home/backend_status_view_model.dart';
import 'features/profile/profile_view_model.dart';
import 'features/settings/theme_view_model.dart';
import 'features/subscription/entitlement_view_model.dart';
import 'repositories/analysis_repository.dart';
import 'repositories/entitlement_repository.dart';
import 'repositories/health_repository.dart';
import 'repositories/ocr_repository.dart';
import 'repositories/product_repository.dart';
import 'services/auth_session_service.dart';
import 'services/billing_service.dart';
import 'services/local_history_storage.dart';
import 'services/local_profile_storage.dart';
import 'services/ocr_service.dart';
import 'services/profile_photo_picker.dart';

/// Uygulamanın kök widget'ı.
///
/// `MultiProvider`, `ApiClient`, repository'ler, yerel profil deposu, cihaz içi
/// OCR servisi, abonelik/kota yöneticisi ve ViewModel'leri tüm ekranların
/// erişebileceği şekilde widget ağacının en üstüne yerleştirir.
class FoodWiseApp extends StatelessWidget {
  const FoodWiseApp({
    super.key,
    this.profileStorage,
    this.historyStorage,
    this.historyPageSize = HistoryViewModel.defaultPageSize,
    this.healthRepository,
    this.productRepository,
    this.analysisRepository,
    this.ocrRepository,
    this.entitlementRepository,
    this.authSessionService,
    this.billingService,
    this.ocrService,
    this.profilePhotoPicker,
  });

  final LocalProfileStorage? profileStorage;
  final LocalHistoryStorage? historyStorage;
  final int historyPageSize;
  final HealthRepository? healthRepository;
  final ProductRepository? productRepository;
  final AnalysisRepository? analysisRepository;
  final OcrRepository? ocrRepository;
  final EntitlementRepository? entitlementRepository;
  final AuthSessionService? authSessionService;
  final BillingService? billingService;
  final OcrService? ocrService;
  final ProfilePhotoPicker? profilePhotoPicker;

  @override
  Widget build(BuildContext context) {
    return MultiProvider(
      providers: [
        Provider<AuthSessionService>(
          create: (_) => authSessionService ?? AuthSessionService(),
          dispose: (_, service) {
            if (authSessionService == null) {
              service.dispose();
            }
          },
        ),
        Provider<BillingService>(
          create: (_) => billingService ?? RevenueCatChannelBillingService(),
        ),
        ProxyProvider<AuthSessionService, ApiClient>(
          update: (_, authService, previous) =>
              previous ??
              ApiClient(
                baseUrl: AppEnv.apiBaseUrl,
                getAuthToken: authService.getValidAccessToken,
                getGuestId: authService.getOrCreateGuestId,
              ),
          dispose: (_, client) => client.dispose(),
        ),
        Provider<OcrService>(
          create: (_) => ocrService ?? MlKitOcrService(),
          dispose: (_, service) {
            if (ocrService == null) {
              service.dispose();
            }
          },
        ),
        Provider<ProfilePhotoPicker>(
          create: (_) => profilePhotoPicker ?? ProfilePhotoPicker(),
        ),
        ProxyProvider<ApiClient, HealthRepository>(
          update: (_, apiClient, _) =>
              healthRepository ?? HealthRepository(apiClient),
        ),
        ProxyProvider<ApiClient, ProductRepository>(
          update: (_, apiClient, _) =>
              productRepository ?? ProductRepository(apiClient),
        ),
        ProxyProvider<ApiClient, AnalysisRepository>(
          update: (_, apiClient, _) =>
              analysisRepository ?? AnalysisRepository(apiClient),
        ),
        ProxyProvider<ApiClient, OcrRepository>(
          update: (_, apiClient, _) => ocrRepository ?? OcrRepository(apiClient),
        ),
        ProxyProvider<ApiClient, EntitlementRepository>(
          update: (_, apiClient, _) =>
              entitlementRepository ?? EntitlementRepository(apiClient),
        ),
        ChangeNotifierProvider<BackendStatusViewModel>(
          create: (context) => BackendStatusViewModel(
            context.read<HealthRepository>(),
          ),
        ),
        ChangeNotifierProvider<EntitlementViewModel>(
          create: (context) {
            final vm = EntitlementViewModel(
              repository: context.read<EntitlementRepository>(),
              authService: context.read<AuthSessionService>(),
              billingService: context.read<BillingService>(),
            );
            vm.initialize();
            return vm;
          },
        ),
        ChangeNotifierProvider<ProfileViewModel>(
          create: (_) => ProfileViewModel(
            storage: profileStorage ?? SharedPreferencesProfileStorage(),
          ),
        ),
        ChangeNotifierProvider<HistoryViewModel>(
          create: (_) => HistoryViewModel(
            storage: historyStorage ?? SharedPreferencesHistoryStorage(),
            pageSize: historyPageSize,
          ),
        ),
        ChangeNotifierProvider<ThemeViewModel>(
          create: (_) => ThemeViewModel()..load(),
        ),
      ],
      child: Consumer<ThemeViewModel>(
        builder: (_, themeVm, _) => MaterialApp(
          title: 'FoodLens',
          debugShowCheckedModeBanner: false,
          theme: AppTheme.light,
          darkTheme: AppTheme.dark,
          themeMode: themeVm.themeMode,
          initialRoute: AppRoutes.home,
          onGenerateRoute: AppRouter.onGenerateRoute,
        ),
      ),
    );
  }
}
