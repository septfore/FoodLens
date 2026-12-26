import 'package:flutter/material.dart';
import 'package:provider/provider.dart';

import '../../config/theme.dart';
import '../../core/widgets/foodwise_logo.dart';
import '../onboarding/onboarding_screen.dart';
import '../profile/profile_view_model.dart';
import 'app_shell_screen.dart';

/// Uygulamanın başlangıç kapısı:
/// - Yerel profil okunuyorsa markalı FoodLens açılış (splash) ekranı,
/// - İlk kez açılıyorsa (profil oluşturulmadıysa) 2 adımlı `OnboardingScreen`,
/// - Profil hazırsa doğrudan ana uygulama (`AppShellScreen`) açılır.
class AppRootGate extends StatelessWidget {
  const AppRootGate({super.key});

  @override
  Widget build(BuildContext context) {
    final profileVm = context.watch<ProfileViewModel>();

    if (profileVm.isLoading) {
      return const _FoodLensSplashScreen();
    }

    if (!profileVm.isOnboardingCompleted) {
      return const OnboardingScreen();
    }

    return const AppShellScreen();
  }
}

class _FoodLensSplashScreen extends StatelessWidget {
  const _FoodLensSplashScreen();

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final accent = AppTheme.accentFor(context);
    return Scaffold(
      body: Center(
        child: Padding(
          padding: const EdgeInsets.all(32),
          child: Column(
            mainAxisSize: MainAxisSize.min,
            children: [
              const FoodLensLogoMark(size: 84, showShadow: true),
              const SizedBox(height: 22),
              Text(
                'FoodLens',
                style: theme.textTheme.headlineMedium?.copyWith(
                  fontWeight: FontWeight.w700,
                ),
              ),
              const SizedBox(height: 6),
              Text(
                'İçindekileri saniyeler içinde anla',
                style: theme.textTheme.bodySmall,
              ),
              const SizedBox(height: 28),
              SizedBox(
                width: 24,
                height: 24,
                child: CircularProgressIndicator(
                  strokeWidth: 2.4,
                  color: accent,
                ),
              ),
            ],
          ),
        ),
      ),
    );
  }
}
