import 'package:flutter/material.dart';
import 'package:provider/provider.dart';

import '../../config/router.dart';
import '../../config/theme.dart';
import '../history/history_view_model.dart';
import '../profile/profile_view_model.dart';
import '../subscription/entitlement_view_model.dart';
import '../subscription/legal_document_screen.dart';
import '../subscription/paywall_screen.dart';
import 'theme_view_model.dart';

/// FoodLens Ayarlar ekranı:
/// - Tema seçimi (Dark Mode Midnight / Light Mode / Sistem),
/// - Alerjen profili kısayolu,
/// - Bildirim tercihi,
/// - FoodLens Pro abonelik & Apple ile Giriş & Satın Alımları Geri Yükle,
/// - Gizlilik Politikası & Kullanım Koşulları (EULA),
/// - Yerel profili sıfırlama ve Apple Review zorunlu "Hesabımı Kalıcı Sil".
class SettingsScreen extends StatelessWidget {
  const SettingsScreen({super.key, this.onOpenProfileTab});

  final VoidCallback? onOpenProfileTab;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final accent = AppTheme.accentFor(context);
    final danger = AppTheme.dangerFor(context);
    final themeVm = context.watch<ThemeViewModel>();
    final entVm = context.watch<EntitlementViewModel>();
    final profileVm = context.watch<ProfileViewModel>();

    return Scaffold(
      appBar: AppBar(title: const Text('Ayarlar')),
      body: ListView(
        padding: const EdgeInsets.fromLTRB(20, 10, 20, 32),
        children: [
          // 1. Görünüm (Dark / Light / Sistem)
          _SectionHeader(title: 'Görünüm'),
          const SizedBox(height: 8),
          Card(
            child: Padding(
              padding: const EdgeInsets.all(14),
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Text(
                    'Tema Tercihi',
                    style: theme.textTheme.titleSmall?.copyWith(
                      fontWeight: FontWeight.w600,
                    ),
                  ),
                  const SizedBox(height: 4),
                  Text(
                    'Midnight Health karanlık mod varsayılan olarak seçilidir; '
                    'dilerseniz aydınlık moda veya sistem ayarına geçebilirsiniz.',
                    style: theme.textTheme.bodySmall,
                  ),
                  const SizedBox(height: 12),
                  Row(
                    children: [
                      Expanded(
                        child: _ThemeOptionButton(
                          label: 'Midnight',
                          icon: Icons.dark_mode_outlined,
                          selected: themeVm.themeMode == ThemeMode.dark,
                          onTap: () => themeVm.setThemeMode(ThemeMode.dark),
                        ),
                      ),
                      const SizedBox(width: 8),
                      Expanded(
                        child: _ThemeOptionButton(
                          label: 'Aydınlık',
                          icon: Icons.light_mode_outlined,
                          selected: themeVm.themeMode == ThemeMode.light,
                          onTap: () => themeVm.setThemeMode(ThemeMode.light),
                        ),
                      ),
                      const SizedBox(width: 8),
                      Expanded(
                        child: _ThemeOptionButton(
                          label: 'Sistem',
                          icon: Icons.brightness_auto_outlined,
                          selected: themeVm.themeMode == ThemeMode.system,
                          onTap: () => themeVm.setThemeMode(ThemeMode.system),
                        ),
                      ),
                    ],
                  ),
                ],
              ),
            ),
          ),
          const SizedBox(height: 20),

          // 2. Abonelik ve Hesap
          _SectionHeader(title: 'Abonelik ve Hesap'),
          const SizedBox(height: 8),
          Card(
            clipBehavior: Clip.antiAlias,
            child: Column(
              children: [
                ListTile(
                  contentPadding: const EdgeInsets.symmetric(
                    horizontal: 16,
                    vertical: 6,
                  ),
                  leading: Container(
                    width: 40,
                    height: 40,
                    decoration: BoxDecoration(
                      color: accent.withValues(alpha: 0.14),
                      borderRadius: BorderRadius.circular(12),
                    ),
                    child: Icon(
                      entVm.isPro
                          ? Icons.workspace_premium_rounded
                          : Icons.auto_awesome_rounded,
                      color: accent,
                    ),
                  ),
                  title: Text(
                    entVm.isPro ? 'FoodLens Pro Aktif' : 'FoodLens Pro',
                    style: theme.textTheme.titleSmall,
                  ),
                  subtitle: Text(
                    entVm.isPro
                        ? 'Sınırsız Vision OCR ve ürün karşılaştırma aktif'
                        : 'Ücretsiz plan · Bu hafta ${entVm.quota.remainingThisWeek}/${entVm.quota.weeklyLimit} akıllı hak',
                    style: theme.textTheme.bodySmall,
                  ),
                  trailing: Icon(
                    Icons.chevron_right_rounded,
                    color: theme.colorScheme.onSurfaceVariant,
                  ),
                  onTap: () => showPaywallScreen(context),
                ),
                const Divider(height: 1),
                if (!entVm.isSignedIn)
                  ListTile(
                    contentPadding: const EdgeInsets.symmetric(
                      horizontal: 16,
                      vertical: 2,
                    ),
                    leading: const Icon(Icons.apple),
                    title: const Text('Apple ile Giriş Yap'),
                    subtitle: Text(
                      'Aboneliğinizi cihazlar arasında güvenle koruyun',
                      style: theme.textTheme.bodySmall,
                    ),
                    trailing: entVm.isBusy
                        ? const SizedBox(
                            width: 18,
                            height: 18,
                            child: CircularProgressIndicator(strokeWidth: 2),
                          )
                        : Icon(
                            Icons.chevron_right_rounded,
                            color: theme.colorScheme.onSurfaceVariant,
                          ),
                    onTap: entVm.isBusy ? null : entVm.signInWithApple,
                  )
                else ...[
                  ListTile(
                    contentPadding: const EdgeInsets.symmetric(
                      horizontal: 16,
                      vertical: 2,
                    ),
                    leading: Icon(Icons.verified_user_outlined, color: accent),
                    title: Text(
                      entVm.authSession?.email ?? 'Apple Hesabı Bağlı',
                    ),
                    subtitle: Text(
                      'Oturum açık · Sağlık verileriniz yalnızca cihazda kalır',
                      style: theme.textTheme.bodySmall,
                    ),
                    trailing: TextButton(
                      onPressed: entVm.isBusy ? null : entVm.signOut,
                      child: const Text('Çıkış'),
                    ),
                  ),
                  const Divider(height: 1),
                  ListTile(
                    contentPadding: const EdgeInsets.symmetric(
                      horizontal: 16,
                      vertical: 2,
                    ),
                    leading: const Icon(Icons.restore_rounded),
                    title: const Text('Satın Alımları Geri Yükle'),
                    onTap: entVm.isBusy ? null : entVm.restorePurchases,
                  ),
                ],
                if (entVm.errorMessage != null || entVm.statusMessage != null)
                  Padding(
                    padding: const EdgeInsets.fromLTRB(16, 0, 16, 12),
                    child: Align(
                      alignment: Alignment.centerLeft,
                      child: Text(
                        entVm.errorMessage ?? entVm.statusMessage!,
                        style: theme.textTheme.bodySmall?.copyWith(
                          color: entVm.errorMessage != null ? danger : accent,
                        ),
                      ),
                    ),
                  ),
              ],
            ),
          ),
          const SizedBox(height: 20),

          // 3. Profil ve Tercihler
          _SectionHeader(title: 'Profil ve Tercihler'),
          const SizedBox(height: 8),
          Card(
            clipBehavior: Clip.antiAlias,
            child: Column(
              children: [
                if (onOpenProfileTab != null) ...[
                  ListTile(
                    contentPadding: const EdgeInsets.symmetric(
                      horizontal: 16,
                      vertical: 2,
                    ),
                    leading: Icon(Icons.shield_outlined, color: accent),
                    title: const Text('Alerjen Profilini Yönet'),
                    subtitle: Text(
                      '${profileVm.restrictions.length} aktif kısıtlama',
                      style: theme.textTheme.bodySmall,
                    ),
                    trailing: Icon(
                      Icons.chevron_right_rounded,
                      color: theme.colorScheme.onSurfaceVariant,
                    ),
                    onTap: onOpenProfileTab,
                  ),
                  const Divider(height: 1),
                ],
                SwitchListTile(
                  contentPadding: const EdgeInsets.symmetric(
                    horizontal: 16,
                    vertical: 2,
                  ),
                  secondary: const Icon(Icons.notifications_none_rounded),
                  title: const Text('Hatırlatma ve Güncellemeler'),
                  subtitle: Text(
                    'Haftalık kota yenilenmesi ve önemli uygulama uyarıları',
                    style: theme.textTheme.bodySmall,
                  ),
                  value: themeVm.notificationsEnabled,
                  onChanged: themeVm.setNotificationsEnabled,
                ),
              ],
            ),
          ),
          const SizedBox(height: 20),

          // 4. Yasal ve Gizlilik
          _SectionHeader(title: 'Gizlilik ve Yasal'),
          const SizedBox(height: 8),
          Card(
            clipBehavior: Clip.antiAlias,
            child: Column(
              children: [
                ListTile(
                  contentPadding: const EdgeInsets.symmetric(horizontal: 16),
                  leading: const Icon(Icons.privacy_tip_outlined),
                  title: const Text('Gizlilik Politikası'),
                  trailing: Icon(
                    Icons.chevron_right_rounded,
                    color: theme.colorScheme.onSurfaceVariant,
                  ),
                  onTap: () => Navigator.of(context).pushNamed(
                    AppRoutes.legalDocument,
                    arguments: LegalDocumentArgs(
                      type: LegalDocumentType.privacyPolicy,
                      url: entVm.status.privacyUrl,
                    ),
                  ),
                ),
                const Divider(height: 1),
                ListTile(
                  contentPadding: const EdgeInsets.symmetric(horizontal: 16),
                  leading: const Icon(Icons.description_outlined),
                  title: const Text('Kullanım Koşulları (EULA)'),
                  trailing: Icon(
                    Icons.chevron_right_rounded,
                    color: theme.colorScheme.onSurfaceVariant,
                  ),
                  onTap: () => Navigator.of(context).pushNamed(
                    AppRoutes.legalDocument,
                    arguments: LegalDocumentArgs(
                      type: LegalDocumentType.termsOfUse,
                      url: entVm.status.termsUrl,
                    ),
                  ),
                ),
              ],
            ),
          ),
          const SizedBox(height: 20),

          // 5. Veri Kontrolü ve Hesap Silme
          _SectionHeader(title: 'Veri Kontrolü'),
          const SizedBox(height: 8),
          Card(
            clipBehavior: Clip.antiAlias,
            child: Column(
              children: [
                ListTile(
                  contentPadding: const EdgeInsets.symmetric(horizontal: 16),
                  leading: Icon(Icons.restart_alt_rounded, color: danger),
                  title: Text(
                    'Yerel Profili Sıfırla ve Yeniden Kur',
                    style: TextStyle(
                      color: danger,
                      fontWeight: FontWeight.w600,
                    ),
                  ),
                  onTap: () => _confirmResetLocal(context, profileVm),
                ),
                if (entVm.isSignedIn) ...[
                  const Divider(height: 1),
                  ListTile(
                    contentPadding: const EdgeInsets.symmetric(horizontal: 16),
                    leading: Icon(Icons.delete_forever_outlined, color: danger),
                    title: Text(
                      'Hesabımı Kalıcı Sil',
                      style: TextStyle(
                        color: danger,
                        fontWeight: FontWeight.w600,
                      ),
                    ),
                    onTap: entVm.isBusy
                        ? null
                        : () => _confirmDeleteAccount(
                            context,
                            entVm: entVm,
                            profileVm: profileVm,
                          ),
                  ),
                ],
              ],
            ),
          ),
        ],
      ),
    );
  }

  Future<void> _confirmResetLocal(
    BuildContext context,
    ProfileViewModel vm,
  ) async {
    final confirmed = await showDialog<bool>(
      context: context,
      builder: (dialogContext) => AlertDialog(
        title: const Text('Yerel profili sıfırla?'),
        content: const Text(
          'Cihazdaki profil isminiz, avatarınız, kayıtlı beslenme '
          'kısıtlamalarınız ve analiz geçmişiniz silinip kurulum ekranına '
          'dönülecektir.',
        ),
        actions: [
          TextButton(
            onPressed: () => Navigator.of(dialogContext).pop(false),
            child: const Text('Vazgeç'),
          ),
          FilledButton(
            style: FilledButton.styleFrom(
              backgroundColor: Theme.of(dialogContext).colorScheme.error,
              foregroundColor: Theme.of(dialogContext).colorScheme.onError,
            ),
            onPressed: () => Navigator.of(dialogContext).pop(true),
            child: const Text('Sıfırla'),
          ),
        ],
      ),
    );
    if (confirmed == true) {
      if (context.mounted) {
        await context.read<HistoryViewModel>().clearAll();
      }
      await vm.resetProfile();
    }
  }

  Future<void> _confirmDeleteAccount(
    BuildContext context, {
    required EntitlementViewModel entVm,
    required ProfileViewModel profileVm,
  }) async {
    final confirmed = await showDialog<bool>(
      context: context,
      builder: (dialogCtx) => AlertDialog(
        title: const Text('Hesabınızı kalıcı olarak silin?'),
        content: const Text(
          'Bu işlem geri alınamaz:\n'
          '• Supabase Auth oturum hesabınız kalıcı silinir.\n'
          '• Sunucudaki abonelik/kota kayıtlarınız temizlenir.\n'
          '• Bu cihazdaki profiliniz, kısıtlamalarınız ve geçmişiniz silinir.\n\n'
          'Aktif bir App Store aboneliğiniz varsa iOS Ayarlar → Abonelikler '
          'üzerinden ayrıca iptal etmeniz gerekir.',
        ),
        actions: [
          TextButton(
            onPressed: () => Navigator.of(dialogCtx).pop(false),
            child: const Text('Vazgeç'),
          ),
          FilledButton(
            style: FilledButton.styleFrom(
              backgroundColor: Theme.of(dialogCtx).colorScheme.error,
              foregroundColor: Theme.of(dialogCtx).colorScheme.onError,
            ),
            onPressed: () => Navigator.of(dialogCtx).pop(true),
            child: const Text('Kalıcı Olarak Sil'),
          ),
        ],
      ),
    );
    if (confirmed != true || !context.mounted) return;

    final deleted = await entVm.deleteAccount();
    if (!context.mounted) return;
    if (deleted) {
      await context.read<HistoryViewModel>().clearAll();
      await profileVm.resetProfile();
      if (context.mounted) {
        ScaffoldMessenger.of(context).showSnackBar(
          const SnackBar(
            content: Text(
              'Hesabınız ve tüm yerel verileriniz kalıcı olarak silindi.',
            ),
          ),
        );
      }
    }
  }
}

class _SectionHeader extends StatelessWidget {
  const _SectionHeader({required this.title});

  final String title;

  @override
  Widget build(BuildContext context) {
    return Text(
      title.toUpperCase(),
      style: Theme.of(context).textTheme.labelMedium?.copyWith(
        fontWeight: FontWeight.w700,
        letterSpacing: 0.8,
      ),
    );
  }
}

class _ThemeOptionButton extends StatelessWidget {
  const _ThemeOptionButton({
    required this.label,
    required this.icon,
    required this.selected,
    required this.onTap,
  });

  final String label;
  final IconData icon;
  final bool selected;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final accent = AppTheme.accentFor(context);
    return InkWell(
      borderRadius: BorderRadius.circular(14),
      onTap: onTap,
      child: Container(
        padding: const EdgeInsets.symmetric(vertical: 12, horizontal: 8),
        decoration: BoxDecoration(
          borderRadius: BorderRadius.circular(14),
          color: selected
              ? accent.withValues(alpha: 0.16)
              : theme.colorScheme.surface,
          border: Border.all(
            color: selected ? accent : theme.colorScheme.outlineVariant,
            width: selected ? 1.5 : 1,
          ),
        ),
        child: Column(
          children: [
            Icon(
              icon,
              size: 20,
              color: selected ? accent : theme.colorScheme.onSurfaceVariant,
            ),
            const SizedBox(height: 5),
            Text(
              label,
              style: theme.textTheme.labelMedium?.copyWith(
                color: selected ? accent : theme.colorScheme.onSurface,
                fontWeight: selected ? FontWeight.w700 : FontWeight.w500,
              ),
            ),
          ],
        ),
      ),
    );
  }
}
