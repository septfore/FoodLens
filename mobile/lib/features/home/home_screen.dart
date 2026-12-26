import 'package:flutter/material.dart';
import 'package:provider/provider.dart';

import '../../config/router.dart';
import '../../config/theme.dart';
import '../../core/widgets/disclaimer_card.dart';
import '../../core/widgets/foodwise_logo.dart';
import '../../models/avatar_option.dart';
import '../profile/profile_view_model.dart';
import '../subscription/entitlement_view_model.dart';
import '../subscription/paywall_screen.dart';

/// FoodLens Ana Sayfa (Midnight Health dashboard).
///
/// Yalın odak:
/// 1. Markalı FoodLens üst çubuğu ve abonelik/kota rozeti,
/// 2. Aktif alerjen profili özet kartı,
/// 3. Birincil odak olan Barkod Tara hero aksiyonu + Etiket Fotoğrafı / 2 Ürün
///    Karşılaştırma / Manuel Giriş / Eksik Ürün Ekle aksiyonları,
/// 4. Sabit tıbbi feragatname notu.
class HomeScreen extends StatelessWidget {
  const HomeScreen({
    super.key,
    required this.onOpenProfileTab,
    this.onOpenHistoryTab,
  });

  final VoidCallback onOpenProfileTab;
  final VoidCallback? onOpenHistoryTab;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final isDark = theme.brightness == Brightness.dark;
    final accent = AppTheme.accentFor(context);
    final warning = AppTheme.warningFor(context);
    final profileVm = context.watch<ProfileViewModel>();
    final entitlementVm = context.watch<EntitlementViewModel>();

    return Scaffold(
      appBar: AppBar(
        titleSpacing: 20,
        title: Row(
          children: [
            const FoodLensLogoMark(size: 32),
            const SizedBox(width: 10),
            Text(
              'FoodLens',
              style: theme.textTheme.titleLarge?.copyWith(
                fontWeight: FontWeight.w700,
                letterSpacing: -0.4,
              ),
            ),
          ],
        ),
        actions: [
          Padding(
            padding: const EdgeInsets.only(right: 20),
            child: InkWell(
              borderRadius: BorderRadius.circular(999),
              onTap: () => showPaywallScreen(context),
              child: Container(
                padding: const EdgeInsets.symmetric(
                  horizontal: 12,
                  vertical: 7,
                ),
                decoration: BoxDecoration(
                  color: entitlementVm.isPro
                      ? warning.withValues(alpha: 0.16)
                      : accent.withValues(alpha: 0.13),
                  borderRadius: BorderRadius.circular(999),
                  border: Border.all(
                    color: entitlementVm.isPro
                        ? warning.withValues(alpha: 0.40)
                        : accent.withValues(alpha: 0.32),
                  ),
                ),
                child: Row(
                  mainAxisSize: MainAxisSize.min,
                  children: [
                    Icon(
                      entitlementVm.isPro
                          ? Icons.workspace_premium_rounded
                          : Icons.auto_awesome_rounded,
                      size: 14,
                      color: entitlementVm.isPro ? warning : accent,
                    ),
                    const SizedBox(width: 5),
                    Text(
                      entitlementVm.shortBadgeLabel,
                      style: theme.textTheme.labelMedium?.copyWith(
                        fontWeight: FontWeight.w600,
                        color: entitlementVm.isPro ? warning : accent,
                      ),
                    ),
                  ],
                ),
              ),
            ),
          ),
        ],
      ),
      body: ListView(
        padding: const EdgeInsets.fromLTRB(20, 10, 20, 28),
        children: [
          // 1. Aktif profil özeti
          Card(
            child: Padding(
              padding: const EdgeInsets.all(16),
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Row(
                    children: [
                      ProfileAvatar(
                        avatarId: profileVm.avatarId,
                        customPhotoBase64: profileVm.customPhotoBase64,
                        radius: 22,
                      ),
                      const SizedBox(width: 12),
                      Expanded(
                        child: Column(
                          crossAxisAlignment: CrossAxisAlignment.start,
                          children: [
                            Text(
                              profileVm.displayName.isEmpty
                                  ? 'Merhaba'
                                  : 'Merhaba, ${profileVm.displayName}',
                              style: theme.textTheme.titleMedium?.copyWith(
                                fontWeight: FontWeight.w600,
                              ),
                            ),
                            const SizedBox(height: 2),
                            Text(
                              'Aktif Kısıtlamalarınız (${profileVm.restrictions.length})',
                              style: theme.textTheme.bodySmall,
                            ),
                          ],
                        ),
                      ),
                      TextButton(
                        onPressed: onOpenProfileTab,
                        child: const Text('Düzenle'),
                      ),
                    ],
                  ),
                  const SizedBox(height: 12),
                  if (profileVm.restrictions.isEmpty)
                    Text(
                      'Henüz kısıtlama seçilmedi. Profil sekmesinden '
                      'alerji, çölyak veya beslenme tercihlerinizi ekleyebilirsiniz.',
                      style: theme.textTheme.bodySmall,
                    )
                  else
                    Wrap(
                      spacing: 6,
                      runSpacing: 6,
                      children: [
                        for (final item in profileVm.restrictions)
                          Container(
                            padding: const EdgeInsets.symmetric(
                              horizontal: 10,
                              vertical: 5,
                            ),
                            decoration: BoxDecoration(
                              color: accent.withValues(alpha: 0.12),
                              borderRadius: BorderRadius.circular(999),
                              border: Border.all(
                                color: accent.withValues(alpha: 0.28),
                              ),
                            ),
                            child: Text(
                              item.displayName,
                              style: theme.textTheme.labelSmall?.copyWith(
                                color: accent,
                                fontWeight: FontWeight.w600,
                              ),
                            ),
                          ),
                      ],
                    ),
                ],
              ),
            ),
          ),
          const SizedBox(height: 22),

          // 2. Ürün Analiz Et — Barkod Tara birincil vurgu
          Text(
            'Ürün Analiz Et',
            style: theme.textTheme.titleMedium?.copyWith(
              fontWeight: FontWeight.w600,
            ),
          ),
          const SizedBox(height: 12),

          // Birincil Hero Buton: Barkod Tara (Mint vurgu)
          Material(
            color: Colors.transparent,
            borderRadius: BorderRadius.circular(20),
            child: InkWell(
              borderRadius: BorderRadius.circular(20),
              onTap: () => Navigator.of(context).pushNamed(AppRoutes.scan),
              child: Ink(
                padding: const EdgeInsets.all(20),
                decoration: BoxDecoration(
                  borderRadius: BorderRadius.circular(20),
                  gradient: LinearGradient(
                    begin: Alignment.topLeft,
                    end: Alignment.bottomRight,
                    colors: isDark
                        ? const [AppTheme.mintAccent, Color(0xFF2DD4BF)]
                        : const [AppTheme.lightMint, Color(0xFF0F766E)],
                  ),
                  boxShadow: [
                    BoxShadow(
                      color: accent.withValues(alpha: isDark ? 0.20 : 0.24),
                      blurRadius: 20,
                      offset: const Offset(0, 8),
                    ),
                  ],
                ),
                child: Row(
                  children: [
                    Expanded(
                      child: Column(
                        crossAxisAlignment: CrossAxisAlignment.start,
                        children: [
                          Text(
                            'Barkod Tara',
                            style: theme.textTheme.titleLarge?.copyWith(
                              color: isDark ? AppTheme.mintInk : Colors.white,
                              fontWeight: FontWeight.w700,
                            ),
                          ),
                          const SizedBox(height: 4),
                          Text(
                            'Kamerayla barkod okutun veya barkod numarası girerek anında analiz edin',
                            style: theme.textTheme.bodySmall?.copyWith(
                              color: (isDark ? AppTheme.mintInk : Colors.white)
                                  .withValues(alpha: 0.82),
                            ),
                          ),
                        ],
                      ),
                    ),
                    const SizedBox(width: 14),
                    Container(
                      width: 54,
                      height: 54,
                      decoration: BoxDecoration(
                        color: (isDark ? Colors.black : Colors.white)
                            .withValues(alpha: 0.14),
                        borderRadius: BorderRadius.circular(16),
                      ),
                      child: Icon(
                        Icons.qr_code_scanner_rounded,
                        size: 28,
                        color: isDark ? AppTheme.mintInk : Colors.white,
                      ),
                    ),
                  ],
                ),
              ),
            ),
          ),
          const SizedBox(height: 12),

          // İkincil 2 Sütunlu Hızlı Kartlar
          Row(
            children: [
              Expanded(
                child: _QuickTileCard(
                  icon: Icons.photo_camera_outlined,
                  tint: accent,
                  title: 'Etiket Fotoğrafı / Galeri',
                  subtitle: 'İçindekiler etiketini fotoğraftan oku',
                  onTap: () => Navigator.of(context).pushNamed(
                    AppRoutes.labelInput,
                    arguments: true,
                  ),
                ),
              ),
              const SizedBox(width: 12),
              Expanded(
                child: _QuickTileCard(
                  icon: Icons.compare_arrows_rounded,
                  tint: warning,
                  title: '2 Ürünü Yan Yana Karşılaştır',
                  subtitle: 'İçerik ve besin farklarını kıyasla',
                  onTap: () =>
                      Navigator.of(context).pushNamed(AppRoutes.compare),
                ),
              ),
            ],
          ),
          const SizedBox(height: 12),

          // Gruplanmış Ek Analiz Seçenekleri
          Card(
            clipBehavior: Clip.antiAlias,
            child: Column(
              children: [
                _CompactActionRow(
                  icon: Icons.edit_note_rounded,
                  title: 'İçerik Listesini Manuel Gir',
                  subtitle: 'İçindekiler metnini yazarak veya yapıştırarak kontrol edin',
                  onTap: () => Navigator.of(context).pushNamed(
                    AppRoutes.labelInput,
                    arguments: false,
                  ),
                ),
                const Divider(height: 1),
                _CompactActionRow(
                  icon: Icons.add_box_outlined,
                  title: 'Eksik Ürün / Besin Verisi Ekle',
                  subtitle:
                      'Bulunmayan ürün veya besin değerlerini moderasyona gönderin',
                  onTap: () => Navigator.of(context).pushNamed(
                    AppRoutes.contributeProduct,
                  ),
                ),
              ],
            ),
          ),
          const SizedBox(height: 22),

          // 3. Tıbbi Feragatname (korunur)
          const DisclaimerCard(),
        ],
      ),
    );
  }
}

class _QuickTileCard extends StatelessWidget {
  const _QuickTileCard({
    required this.icon,
    required this.tint,
    required this.title,
    required this.subtitle,
    required this.onTap,
  });

  final IconData icon;
  final Color tint;
  final String title;
  final String subtitle;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    return Card(
      clipBehavior: Clip.antiAlias,
      child: InkWell(
        onTap: onTap,
        child: Padding(
          padding: const EdgeInsets.all(16),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Container(
                width: 44,
                height: 44,
                decoration: BoxDecoration(
                  color: tint.withValues(alpha: 0.14),
                  borderRadius: BorderRadius.circular(13),
                ),
                child: Icon(icon, color: tint, size: 22),
              ),
              const SizedBox(height: 14),
              Text(
                title,
                maxLines: 2,
                overflow: TextOverflow.ellipsis,
                style: theme.textTheme.titleSmall?.copyWith(
                  fontSize: 15,
                  fontWeight: FontWeight.w600,
                ),
              ),
              const SizedBox(height: 4),
              Text(
                subtitle,
                maxLines: 2,
                overflow: TextOverflow.ellipsis,
                style: theme.textTheme.bodySmall?.copyWith(fontSize: 12.5),
              ),
            ],
          ),
        ),
      ),
    );
  }
}

class _CompactActionRow extends StatelessWidget {
  const _CompactActionRow({
    required this.icon,
    required this.title,
    required this.subtitle,
    required this.onTap,
  });

  final IconData icon;
  final String title;
  final String subtitle;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    return InkWell(
      onTap: onTap,
      child: Padding(
        padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 14),
        child: Row(
          children: [
            Container(
              width: 40,
              height: 40,
              decoration: BoxDecoration(
                color: theme.colorScheme.surfaceContainerHigh,
                borderRadius: BorderRadius.circular(12),
              ),
              child: Icon(
                icon,
                color: theme.colorScheme.onSurface,
                size: 20,
              ),
            ),
            const SizedBox(width: 14),
            Expanded(
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Text(
                    title,
                    style: theme.textTheme.titleSmall?.copyWith(
                      fontSize: 15,
                      fontWeight: FontWeight.w600,
                    ),
                  ),
                  const SizedBox(height: 2),
                  Text(
                    subtitle,
                    style: theme.textTheme.bodySmall?.copyWith(fontSize: 13),
                  ),
                ],
              ),
            ),
            const SizedBox(width: 8),
            Icon(
              Icons.chevron_right_rounded,
              color: theme.colorScheme.onSurfaceVariant,
            ),
          ],
        ),
      ),
    );
  }
}
