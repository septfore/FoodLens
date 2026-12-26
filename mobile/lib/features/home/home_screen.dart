import 'package:flutter/material.dart';
import 'package:provider/provider.dart';

import '../../config/router.dart';
import '../../core/widgets/disclaimer_card.dart';
import '../../core/widgets/status_banner.dart';
import '../../data/mock_data.dart';
import '../../models/avatar_option.dart';
import '../../models/enums.dart';
import '../history/history_view_model.dart';
import '../profile/profile_view_model.dart';
import '../subscription/entitlement_view_model.dart';
import '../subscription/paywall_screen.dart';
import 'backend_status_view_model.dart';

/// Uygulamanın ana ekranı.
///
/// Kullanıcıya:
/// 1. Yerel FastAPI backend bağlantı durumunu (canlı `/v1/health` kontrolü),
/// 2. Profilindeki aktif beslenme kısıtlamalarının hızlı özetini,
/// 3. 3 analiz giriş yolunu (barkod, etiket fotoğrafı, manuel giriş),
/// 4. Örnek analiz sonuçlarını sunar.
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
    final profileVm = context.watch<ProfileViewModel>();
    final historyVm = context.watch<HistoryViewModel>();
    final entitlementVm = context.watch<EntitlementViewModel>();

    return Scaffold(
      appBar: AppBar(
        title: const Text('FoodWise'),
        actions: [
          Padding(
            padding: const EdgeInsets.only(right: 12),
            child: ActionChip(
              visualDensity: VisualDensity.compact,
              avatar: Icon(
                entitlementVm.isPro
                    ? Icons.workspace_premium
                    : Icons.bolt_outlined,
                size: 16,
                color: theme.colorScheme.primary,
              ),
              label: Text(entitlementVm.shortBadgeLabel),
              onPressed: () => showPaywallScreen(context),
            ),
          ),
        ],
      ),
      body: ListView(
        padding: const EdgeInsets.fromLTRB(16, 8, 16, 24),
        children: [
          // Backend canlı bağlantı durumu kartı
          const _BackendStatusCard(),
          const SizedBox(height: 12),

          // Kullanıcı karşılama ve aktif profil özeti
          Card(
            child: Padding(
              padding: const EdgeInsets.all(14),
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Row(
                    children: [
                      ProfileAvatar(
                        avatarId: profileVm.avatarId,
                        customPhotoBase64: profileVm.customPhotoBase64,
                        radius: 20,
                      ),
                      const SizedBox(width: 10),
                      Expanded(
                        child: Column(
                          crossAxisAlignment: CrossAxisAlignment.start,
                          children: [
                            Text(
                              profileVm.displayName.isEmpty
                                  ? 'Merhaba'
                                  : 'Merhaba, ${profileVm.displayName}',
                              style: theme.textTheme.titleSmall?.copyWith(
                                fontWeight: FontWeight.w700,
                              ),
                            ),
                            Text(
                              'Aktif Kısıtlamalarınız (${profileVm.restrictions.length})',
                              style: theme.textTheme.bodySmall?.copyWith(
                                color: theme.colorScheme.onSurfaceVariant,
                              ),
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
                  const SizedBox(height: 8),
                  if (profileVm.restrictions.isEmpty)
                    Text(
                      'Henüz kısıtlama seçilmedi. Profil sekmesinden '
                      'alerji, çölyak veya beslenme tercihlerinizi ekleyebilirsiniz.',
                      style: theme.textTheme.bodySmall?.copyWith(
                        color: theme.colorScheme.onSurfaceVariant,
                      ),
                    )
                  else
                    Wrap(
                      spacing: 6,
                      runSpacing: 6,
                      children: [
                        for (final item in profileVm.restrictions)
                          Chip(
                            visualDensity: VisualDensity.compact,
                            label: Text(item.displayName),
                          ),
                      ],
                    ),
                ],
              ),
            ),
          ),
          const SizedBox(height: 20),

          Text(
            'Ürün Analiz Et',
            style: theme.textTheme.titleMedium?.copyWith(
              fontWeight: FontWeight.w700,
            ),
          ),
          const SizedBox(height: 10),

          _ActionCard(
            icon: Icons.qr_code_scanner,
            title: 'Barkod Tara',
            subtitle: 'Ürün barkodunu okutun veya barkod numarasını girin',
            onTap: () => Navigator.of(context).pushNamed(AppRoutes.scan),
          ),
          const SizedBox(height: 10),
          _ActionCard(
            icon: Icons.photo_camera_outlined,
            title: 'Etiket Fotoğrafı / Galeri',
            subtitle: 'İçindekiler etiketini okutup kontrol ederek analiz edin',
            onTap: () => Navigator.of(context).pushNamed(
              AppRoutes.labelInput,
              arguments: true,
            ),
          ),
          const SizedBox(height: 10),
          _ActionCard(
            icon: Icons.edit_note_outlined,
            title: 'İçerik Listesini Manuel Gir',
            subtitle: 'İçindekiler metnini yazarak veya yapıştırarak kontrol edin',
            onTap: () => Navigator.of(context).pushNamed(
              AppRoutes.labelInput,
              arguments: false,
            ),
          ),
          const SizedBox(height: 10),
          _ActionCard(
            icon: Icons.compare_arrows,
            title: '2 Ürünü Yan Yana Karşılaştır',
            subtitle:
                'Herhangi iki ürünü barkod, etiket fotoğrafı veya geçmişten seçip besin ve içerik farklarını kıyaslayın',
            onTap: () => Navigator.of(context).pushNamed(AppRoutes.compare),
          ),
          const SizedBox(height: 10),
          _ActionCard(
            icon: Icons.add_box_outlined,
            title: 'Eksik Ürün / Besin Verisi Ekle',
            subtitle:
                'Bulunmayan ürün veya besin değerlerini ortak kataloğa kaydedin',
            onTap: () => Navigator.of(context).pushNamed(
              AppRoutes.contributeProduct,
            ),
          ),
          const SizedBox(height: 24),

          if (historyVm.items.isNotEmpty) ...[
            Row(
              children: [
                Expanded(
                  child: Text(
                    'Son Analizleriniz',
                    style: theme.textTheme.titleMedium?.copyWith(
                      fontWeight: FontWeight.w700,
                    ),
                  ),
                ),
                if (onOpenHistoryTab != null)
                  TextButton(
                    onPressed: onOpenHistoryTab,
                    child: const Text('Tümünü Gör'),
                  ),
              ],
            ),
            const SizedBox(height: 6),
            for (final recent in historyVm.items.take(3)) ...[
              Card(
                clipBehavior: Clip.antiAlias,
                child: ListTile(
                  onTap: () => Navigator.of(context).pushNamed(
                    AppRoutes.analysis,
                    arguments: recent,
                  ),
                  title: Text(
                    recent.productName,
                    style: const TextStyle(fontWeight: FontWeight.w600),
                  ),
                  subtitle: Text(
                    '${recent.inputType.labelTr} · ${recent.createdAtTr}',
                  ),
                  trailing: StatusChip(status: recent.overallStatus),
                ),
              ),
              const SizedBox(height: 8),
            ],
            const SizedBox(height: 16),
          ],

          Text(
            'Örnek Analiz Sonuçları (4 Durum)',
            style: theme.textTheme.titleMedium?.copyWith(
              fontWeight: FontWeight.w700,
            ),
          ),
          const SizedBox(height: 4),
          Text(
            'Her durumun arayüzde nasıl gösterildiğini incelemek için bir '
            'ürüne dokunun.',
            style: theme.textTheme.bodySmall?.copyWith(
              color: theme.colorScheme.onSurfaceVariant,
            ),
          ),
          const SizedBox(height: 10),

          for (final sample in MockData.initialAnalyses()) ...[
            Card(
              clipBehavior: Clip.antiAlias,
              child: ListTile(
                onTap: () => Navigator.of(context).pushNamed(
                  AppRoutes.analysis,
                  arguments: sample,
                ),
                title: Text(
                  sample.productName,
                  style: const TextStyle(fontWeight: FontWeight.w600),
                ),
                subtitle: Text(sample.brand ?? sample.source.labelTr),
                trailing: StatusChip(status: sample.overallStatus),
              ),
            ),
            const SizedBox(height: 8),
          ],

          const SizedBox(height: 12),
          const DisclaimerCard(),
        ],
      ),
    );
  }
}

class _BackendStatusCard extends StatelessWidget {
  const _BackendStatusCard();

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final vm = context.watch<BackendStatusViewModel>();

    return Card(
      child: Padding(
        padding: const EdgeInsets.all(14),
        child: switch (vm.state) {
          BackendConnectionState.checking => Row(
            children: [
              const SizedBox(
                width: 18,
                height: 18,
                child: CircularProgressIndicator(strokeWidth: 2),
              ),
              const SizedBox(width: 12),
              Expanded(
                child: Text(
                  'Backend bağlantısı kontrol ediliyor...',
                  style: theme.textTheme.bodyMedium,
                ),
              ),
            ],
          ),
          BackendConnectionState.connected => Row(
            children: [
              Icon(
                Icons.cloud_done_outlined,
                color: theme.colorScheme.primary,
              ),
              const SizedBox(width: 12),
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text(
                      'Backend bağlı',
                      style: theme.textTheme.titleSmall?.copyWith(
                        fontWeight: FontWeight.w700,
                        color: theme.colorScheme.primary,
                      ),
                    ),
                    Text(
                      '${vm.health?.service ?? 'foodwise-api'} · v${vm.health?.version ?? '-'}',
                      style: theme.textTheme.bodySmall?.copyWith(
                        color: theme.colorScheme.onSurfaceVariant,
                      ),
                    ),
                  ],
                ),
              ),
              IconButton(
                tooltip: 'Bağlantıyı yeniden kontrol et',
                onPressed: vm.checkConnection,
                icon: const Icon(Icons.refresh),
              ),
            ],
          ),
          BackendConnectionState.error => Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Row(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Icon(
                    Icons.cloud_off_outlined,
                    color: theme.colorScheme.error,
                  ),
                  const SizedBox(width: 12),
                  Expanded(
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        Text(
                          'Backend bağlantısı yok',
                          style: theme.textTheme.titleSmall?.copyWith(
                            fontWeight: FontWeight.w700,
                            color: theme.colorScheme.error,
                          ),
                        ),
                        const SizedBox(height: 2),
                        Text(
                          vm.errorMessage ?? 'Sunucuya ulaşılamadı.',
                          style: theme.textTheme.bodySmall?.copyWith(
                            color: theme.colorScheme.onSurfaceVariant,
                          ),
                        ),
                        const SizedBox(height: 2),
                        Text(
                          'Hedef adres: ${vm.baseUrl}',
                          style: theme.textTheme.labelSmall?.copyWith(
                            color: theme.colorScheme.onSurfaceVariant,
                          ),
                        ),
                      ],
                    ),
                  ),
                ],
              ),
              const SizedBox(height: 10),
              Align(
                alignment: Alignment.centerRight,
                child: FilledButton.tonalIcon(
                  onPressed: vm.checkConnection,
                  icon: const Icon(Icons.refresh, size: 18),
                  label: const Text('Tekrar Dene'),
                ),
              ),
            ],
          ),
        },
      ),
    );
  }
}

class _ActionCard extends StatelessWidget {
  const _ActionCard({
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

    return Card(
      clipBehavior: Clip.antiAlias,
      child: InkWell(
        onTap: onTap,
        child: Padding(
          padding: const EdgeInsets.all(14),
          child: Row(
            children: [
              Container(
                padding: const EdgeInsets.all(12),
                decoration: BoxDecoration(
                  color: theme.colorScheme.primaryContainer,
                  borderRadius: BorderRadius.circular(12),
                ),
                child: Icon(
                  icon,
                  color: theme.colorScheme.onPrimaryContainer,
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
                        fontWeight: FontWeight.w700,
                      ),
                    ),
                    const SizedBox(height: 2),
                    Text(
                      subtitle,
                      style: theme.textTheme.bodySmall?.copyWith(
                        color: theme.colorScheme.onSurfaceVariant,
                      ),
                    ),
                  ],
                ),
              ),
              Icon(
                Icons.chevron_right,
                color: theme.colorScheme.onSurfaceVariant,
              ),
            ],
          ),
        ),
      ),
    );
  }
}
