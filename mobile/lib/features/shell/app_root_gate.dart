import 'package:flutter/material.dart';
import 'package:provider/provider.dart';

import '../../core/widgets/loading_view.dart';
import '../onboarding/onboarding_screen.dart';
import '../profile/profile_view_model.dart';
import 'app_shell_screen.dart';

/// Uygulamanın başlangıç kapısı:
/// - Yerel profil okunuyorsa yükleme ekranı,
/// - İlk kez açılıyorsa (profil oluşturulmadıysa) 2 adımlı `OnboardingScreen`,
/// - Profil hazırsa doğrudan ana uygulama (`AppShellScreen`) açılır.
class AppRootGate extends StatelessWidget {
  const AppRootGate({super.key});

  @override
  Widget build(BuildContext context) {
    final profileVm = context.watch<ProfileViewModel>();

    if (profileVm.isLoading) {
      return const Scaffold(
        body: LoadingView(message: 'Profil yükleniyor...'),
      );
    }

    if (!profileVm.isOnboardingCompleted) {
      return const OnboardingScreen();
    }

    return const AppShellScreen();
  }
}
