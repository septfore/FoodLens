import 'package:flutter/material.dart';
import 'package:provider/provider.dart';

import 'config/router.dart';
import 'config/theme.dart';
import 'features/history/history_view_model.dart';
import 'features/profile/profile_view_model.dart';

/// Uygulamanın kök widget'ı.
///
/// `MultiProvider`, ViewModel'leri tüm ekranların erişebileceği şekilde
/// widget ağacının en üstüne yerleştirir.
class FoodWiseApp extends StatelessWidget {
  const FoodWiseApp({super.key});

  @override
  Widget build(BuildContext context) {
    return MultiProvider(
      providers: [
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
