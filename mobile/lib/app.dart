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

/// Uygulamanın kök widget'ı.
///
/// `MultiProvider`, `ApiClient`, repository'ler ve ViewModel'leri tüm
/// ekranların erişebileceği şekilde widget ağacının en üstüne yerleştirir.
/// Testlerde gerçek ağ çağrısı yapmamak için isteğe bağlı repository'ler
/// enjekte edilebilir.
class FoodWiseApp extends StatelessWidget {
  const FoodWiseApp({
    super.key,
    this.healthRepository,
    this.productRepository,
  });

  final HealthRepository? healthRepository;
  final ProductRepository? productRepository;

  @override
  Widget build(BuildContext context) {
    return MultiProvider(
      providers: [
        Provider<ApiClient>(
          create: (_) => ApiClient(baseUrl: AppEnv.apiBaseUrl),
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
        ChangeNotifierProvider<BackendStatusViewModel>(
          create: (context) => BackendStatusViewModel(
            context.read<HealthRepository>(),
          ),
        ),
        ChangeNotifierProvider(create: (_) => ProfileViewModel()),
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
