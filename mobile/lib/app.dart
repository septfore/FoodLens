import 'package:flutter/material.dart';
import 'package:provider/provider.dart';

import 'config/env.dart';
import 'config/router.dart';
import 'config/theme.dart';
import 'core/api_client.dart';
import 'features/history/history_view_model.dart';
import 'features/home/backend_status_view_model.dart';
import 'features/profile/profile_view_model.dart';
import 'repositories/health_repository.dart';
import 'repositories/product_repository.dart';
import 'repositories/profile_repository.dart';
import 'services/auth_service.dart';

/// Uygulamanın kök widget'ı.
///
/// `MultiProvider`, `AuthService`, `ApiClient`, repository'ler ve
/// ViewModel'leri tüm ekranların erişebileceği şekilde widget ağacının
/// en üstüne yerleştirir.
class FoodWiseApp extends StatelessWidget {
  const FoodWiseApp({
    super.key,
    this.authService,
    this.healthRepository,
    this.productRepository,
    this.profileRepository,
  });

  final AuthService? authService;
  final HealthRepository? healthRepository;
  final ProductRepository? productRepository;
  final ProfileRepository? profileRepository;

  @override
  Widget build(BuildContext context) {
    return MultiProvider(
      providers: [
        if (authService != null)
          ChangeNotifierProvider<AuthService>.value(value: authService!)
        else
          ChangeNotifierProvider<AuthService>(
            create: (_) => SupabaseAuthService(),
          ),
        ProxyProvider<AuthService, ApiClient>(
          update: (_, auth, previous) =>
              previous ??
              ApiClient(
                baseUrl: AppEnv.apiBaseUrl,
                getAuthToken: () async => auth.accessToken,
              ),
          dispose: (_, client) => client.dispose(),
        ),
        ProxyProvider<ApiClient, HealthRepository>(
          update: (_, apiClient, _) =>
              healthRepository ?? HealthRepository(apiClient),
        ),
        ProxyProvider<ApiClient, ProductRepository>(
          update: (_, apiClient, _) =>
              productRepository ?? ProductRepository(apiClient),
        ),
        ProxyProvider<ApiClient, ProfileRepository>(
          update: (_, apiClient, _) =>
              profileRepository ?? ProfileRepository(apiClient),
        ),
        ChangeNotifierProvider<BackendStatusViewModel>(
          create: (context) => BackendStatusViewModel(
            context.read<HealthRepository>(),
          ),
        ),
        ChangeNotifierProvider<ProfileViewModel>(
          create: (context) => ProfileViewModel(
            authService: context.read<AuthService>(),
            repository: context.read<ProfileRepository>(),
          ),
        ),
        ChangeNotifierProvider(create: (_) => HistoryViewModel()),
      ],
      child: MaterialApp(
        title: 'FoodWise',
        debugShowCheckedModeBanner: false,
        theme: AppTheme.light,
        initialRoute: AppRoutes.home,
        onGenerateRoute: AppRouter.onGenerateRoute,
      ),
    );
  }
}
