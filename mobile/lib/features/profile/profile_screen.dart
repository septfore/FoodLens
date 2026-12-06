import 'package:flutter/material.dart';
import 'package:provider/provider.dart';

import '../../config/router.dart';
import '../../core/widgets/empty_view.dart';
import '../../core/widgets/error_view.dart';
import '../../core/widgets/loading_view.dart';
import '../../models/enums.dart';
import '../../models/user_restriction.dart';
import 'profile_view_model.dart';

/// Kullanıcının oturum, KVKK sağlık verisi açık rızası ve 4 gruptaki kalıcı
/// beslenme kısıtlamalarını yönettiği ekran.
class ProfileScreen extends StatelessWidget {
  const ProfileScreen({super.key});

  @override
  Widget build(BuildContext context) {
    final vm = context.watch<ProfileViewModel>();

    return Scaffold(
      appBar: AppBar(
        title: const Text('Beslenme Profilim'),
        actions: [
          if (vm.state == ProfileViewState.loaded && vm.hasHealthConsent)
            IconButton(
              tooltip: 'Kısıtlama ekle',
              onPressed: vm.isSaving
                  ? null
                  : () => _showAddRestrictionSheet(context),
              icon: const Icon(Icons.add),
            ),
        ],
      ),
      body: switch (vm.state) {
        ProfileViewState.signedOut => _SignedOutProfileView(
          onOpenAuth: () => Navigator.of(context).pushNamed(AppRoutes.auth),
        ),
        ProfileViewState.loading => const LoadingView(
          message: 'Profil ve kısıtlamalar yükleniyor...',
        ),
        ProfileViewState.error => ErrorView(
          message: vm.errorMessage ?? 'Profil bilgileri alınamadı.',
          onRetry: vm.loadProfile,
        ),
        ProfileViewState.loaded => _LoadedProfileBody(
          onAddRestriction: () => _showAddRestrictionSheet(context),
        ),
      },
      floatingActionButton:
          vm.state == ProfileViewState.loaded && vm.hasHealthConsent
              ? FloatingActionButton.extended(
                  onPressed: vm.isSaving
                      ? null
                      : () => _showAddRestrictionSheet(context),
                  icon: const Icon(Icons.add),
                  label: const Text('Kısıtlama Ekle'),
                )
              : null,
    );
  }

  Future<void> _showAddRestrictionSheet(BuildContext context) async {
    await showModalBottomSheet<void>(
      context: context,
      isScrollControlled: true,
      showDragHandle: true,
      builder: (_) => const _AddRestrictionSheet(),
    );
  }
}

class _SignedOutProfileView extends StatelessWidget {
  const _SignedOutProfileView({required this.onOpenAuth});

  final VoidCallback onOpenAuth;

  @override
  Widget build(BuildContext context) {
    return EmptyView(
      icon: Icons.lock_person_outlined,
      title: 'Kişisel profiliniz için giriş yapın',
      message:
          'Alerji, intolerans ve beslenme tercihlerinizi KVKK açık rızasıyla '
          'güvenle saklamak için hesabınızla giriş yapın veya yeni bir test '
          'hesabı oluşturun.',
      actionLabel: 'Giriş Yap / Kayıt Ol',
      onAction: onOpenAuth,
    );
  }
}

class _LoadedProfileBody extends StatelessWidget {
  const _LoadedProfileBody({required this.onAddRestriction});

  final VoidCallback onAddRestriction;

  @override
  Widget build(BuildContext context) {
    final vm = context.watch<ProfileViewModel>();
    final theme = Theme.of(context);

    return ListView(
      padding: const EdgeInsets.fromLTRB(16, 8, 16, 96),
      children: [
        if (vm.isSaving) ...[
          const LinearProgressIndicator(),
          const SizedBox(height: 12),
        ],

        // 1. Hesap bilgi kartı
        Card(
          child: Padding(
            padding: const EdgeInsets.all(14),
            child: Row(
              children: [
                CircleAvatar(
                  backgroundColor: theme.colorScheme.primaryContainer,
                  child: Icon(
                    Icons.person_outline,
                    color: theme.colorScheme.onPrimaryContainer,
                  ),
                ),
                const SizedBox(width: 12),
                Expanded(
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Text(
                        vm.profile?.displayName ?? 'FoodWise Kullanıcısı',
                        style: theme.textTheme.titleSmall?.copyWith(
                          fontWeight: FontWeight.w700,
                        ),
                      ),
                      if (vm.userEmail != null)
                        Text(
                          vm.userEmail!,
                          style: theme.textTheme.bodySmall?.copyWith(
                            color: theme.colorScheme.onSurfaceVariant,
                          ),
                        ),
                    ],
                  ),
                ),
                TextButton.icon(
                  onPressed: vm.isSaving ? null : vm.signOut,
                  icon: const Icon(Icons.logout, size: 18),
                  label: const Text('Çıkış'),
                ),
              ],
            ),
          ),
        ),
        const SizedBox(height: 14),

        if (vm.actionError != null) ...[
          Card(
            color: theme.colorScheme.errorContainer,
            child: Padding(
              padding: const EdgeInsets.all(12),
              child: Text(
                vm.actionError!,
                style: theme.textTheme.bodySmall?.copyWith(
                  color: theme.colorScheme.onErrorContainer,
                ),
              ),
            ),
          ),
          const SizedBox(height: 14),
        ],

        // 2. KVKK Açık Rıza ekranı (rıza yoksa kısıtlama eklenemez)
        if (!vm.hasHealthConsent) ...[
          _KvkkConsentCard(
            isSaving: vm.isSaving,
            onGrant: () async {
              final ok = await vm.setHealthConsent(granted: true);
              if (ok && context.mounted) {
                ScaffoldMessenger.of(context).showSnackBar(
                  const SnackBar(
                    content: Text(
                      'Açık rızanız kaydedildi. Artık kısıtlama ekleyebilirsiniz.',
                    ),
                  ),
                );
              }
            },
          ),
        ] else ...[
          if (vm.restrictions.isEmpty)
            Card(
              child: Padding(
                padding: const EdgeInsets.all(16),
                child: Column(
                  children: [
                    Icon(
                      Icons.playlist_add_outlined,
                      size: 36,
                      color: theme.colorScheme.primary,
                    ),
                    const SizedBox(height: 8),
                    Text(
                      'Henüz kısıtlama eklenmedi',
                      style: theme.textTheme.titleSmall?.copyWith(
                        fontWeight: FontWeight.w700,
                      ),
                    ),
                    const SizedBox(height: 4),
                    Text(
                      'Alerji, intolerans, hastalık kaynaklı kısıtlama veya '
                      'kişisel tercihlerinizi ekleyin.',
                      style: theme.textTheme.bodySmall?.copyWith(
                        color: theme.colorScheme.onSurfaceVariant,
                      ),
                      textAlign: TextAlign.center,
                    ),
                    const SizedBox(height: 12),
                    FilledButton.tonal(
                      onPressed: vm.isSaving ? null : onAddRestriction,
                      child: const Text('İlk Kısıtlamayı Ekle'),
                    ),
                  ],
                ),
              ),
            )
          else
            for (final kind in RestrictionKind.values) ...[
              _RestrictionGroupSection(
                kind: kind,
                items: vm.byKind(kind),
              ),
              const SizedBox(height: 12),
            ],
        ],

        const SizedBox(height: 16),

        // 3. KVKK Veri ve Hesap Hakları
        Card(
          child: Padding(
            padding: const EdgeInsets.all(14),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text(
                  'Gizlilik ve KVKK Haklarınız',
                  style: theme.textTheme.titleSmall?.copyWith(
                    fontWeight: FontWeight.w700,
                  ),
                ),
                const SizedBox(height: 4),
                Text(
                  'Sağlık bilgisi içeren kısıtlamalarınız yalnızca size özel '
                  'ürün değerlendirmesi için saklanır ve yapay zekâ (Gemini) '
                  'servisine asla gönderilmez.',
                  style: theme.textTheme.bodySmall?.copyWith(
                    color: theme.colorScheme.onSurfaceVariant,
                  ),
                ),
                const SizedBox(height: 10),
                if (vm.hasHealthConsent)
                  SizedBox(
                    width: double.infinity,
                    child: OutlinedButton.icon(
                      onPressed: vm.isSaving
                          ? null
                          : () => _confirmRevokeConsent(context, vm),
                      icon: const Icon(Icons.privacy_tip_outlined, size: 18),
                      label: const Text(
                        'Açık Rızayı Geri Çek ve Kısıtlamaları Sil',
                      ),
                    ),
                  ),
                const SizedBox(height: 8),
                SizedBox(
                  width: double.infinity,
                  child: OutlinedButton.icon(
                    style: OutlinedButton.styleFrom(
                      foregroundColor: theme.colorScheme.error,
                    ),
                    onPressed: vm.isSaving
                        ? null
                        : () => _confirmDeleteAccount(context, vm),
                    icon: const Icon(Icons.delete_forever_outlined, size: 18),
                    label: const Text('Hesabımı ve Tüm Verilerimi Kalıcı Sil'),
                  ),
                ),
              ],
            ),
          ),
        ),
      ],
    );
  }

  Future<void> _confirmRevokeConsent(
    BuildContext context,
    ProfileViewModel vm,
  ) async {
    final confirmed = await showDialog<bool>(
      context: context,
      builder: (dialogContext) => AlertDialog(
        title: const Text('Açık rızayı geri çek?'),
        content: const Text(
          'KVKK gereği sağlık verisi açık rızanızı geri çektiğinizde '
          'kayıtlı tüm beslenme kısıtlamalarınız silinir.',
        ),
        actions: [
          TextButton(
            onPressed: () => Navigator.of(dialogContext).pop(false),
            child: const Text('Vazgeç'),
          ),
          FilledButton(
            onPressed: () => Navigator.of(dialogContext).pop(true),
            child: const Text('Geri Çek'),
          ),
        ],
      ),
    );
    if (confirmed == true) {
      await vm.setHealthConsent(granted: false);
    }
  }

  Future<void> _confirmDeleteAccount(
    BuildContext context,
    ProfileViewModel vm,
  ) async {
    final confirmed = await showDialog<bool>(
      context: context,
      builder: (dialogContext) => AlertDialog(
        title: const Text('Hesabı kalıcı olarak sil?'),
        content: const Text(
          'Hesabınız, beslenme kısıtlamalarınız ve geçmiş analizleriniz '
          'veritabanından geri alınamaz şekilde silinecektir.',
        ),
        actions: [
          TextButton(
            onPressed: () => Navigator.of(dialogContext).pop(false),
            child: const Text('Vazgeç'),
          ),
          FilledButton(
            style: FilledButton.styleFrom(
              backgroundColor: Theme.of(dialogContext).colorScheme.error,
            ),
            onPressed: () => Navigator.of(dialogContext).pop(true),
            child: const Text('Kalıcı Sil'),
          ),
        ],
      ),
    );
    if (confirmed == true) {
      final ok = await vm.deleteAccount();
      if (ok && context.mounted) {
        ScaffoldMessenger.of(context).showSnackBar(
          const SnackBar(
            content: Text('Hesabınız ve tüm verileriniz kalıcı olarak silindi.'),
          ),
        );
      }
    }
  }
}

class _KvkkConsentCard extends StatelessWidget {
  const _KvkkConsentCard({
    required this.isSaving,
    required this.onGrant,
  });

  final bool isSaving;
  final VoidCallback onGrant;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);

    return Card(
      child: Padding(
        padding: const EdgeInsets.all(16),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Row(
              children: [
                Icon(
                  Icons.verified_user_outlined,
                  color: theme.colorScheme.primary,
                ),
                const SizedBox(width: 10),
                Expanded(
                  child: Text(
                    'KVKK Aydınlatma ve Sağlık Verisi Açık Rızası',
                    style: theme.textTheme.titleSmall?.copyWith(
                      fontWeight: FontWeight.w700,
                    ),
                  ),
                ),
              ],
            ),
            const SizedBox(height: 10),
            Text(
              '• Alerji, intolerans ve çölyak gibi beslenme kısıtlamaları '
              'KVKK kapsamında özel nitelikli kişisel veri sayılır.\n'
              '• Yalnızca seçtiğiniz kısıtlama kodları saklanır; hastalık adı, '
              'ilaç veya gereksiz sağlık bilgisi istenmez.\n'
              '• Kısıtlama bilgileriniz Gemini yapay zekâ servisine asla '
              'gönderilmez.\n'
              '• Açık rızanızı istediğiniz zaman geri çekebilir veya hesabınızı '
              'kalıcı olarak silebilirsiniz.',
              style: theme.textTheme.bodySmall?.copyWith(
                color: theme.colorScheme.onSurfaceVariant,
                height: 1.45,
              ),
            ),
            const SizedBox(height: 14),
            SizedBox(
              width: double.infinity,
              child: FilledButton.icon(
                onPressed: isSaving ? null : onGrant,
                icon: const Icon(Icons.check_circle_outline),
                label: const Text('Okudum, Açık Rıza Veriyorum'),
              ),
            ),
          ],
        ),
      ),
    );
  }
}

class _RestrictionGroupSection extends StatelessWidget {
  const _RestrictionGroupSection({
    required this.kind,
    required this.items,
  });

  final RestrictionKind kind;
  final List<UserRestriction> items;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final vm = context.read<ProfileViewModel>();

    return Card(
      child: Padding(
        padding: const EdgeInsets.all(14),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Row(
              children: [
                Icon(
                  _iconForKind(kind),
                  size: 20,
                  color: theme.colorScheme.primary,
                ),
                const SizedBox(width: 8),
                Expanded(
                  child: Text(
                    kind.labelTr,
                    style: theme.textTheme.titleSmall?.copyWith(
                      fontWeight: FontWeight.w700,
                    ),
                  ),
                ),
                Text(
                  '${items.length}',
                  style: theme.textTheme.labelMedium?.copyWith(
                    color: theme.colorScheme.onSurfaceVariant,
                  ),
                ),
              ],
            ),
            const SizedBox(height: 4),
            Text(
              kind.descriptionTr,
              style: theme.textTheme.bodySmall?.copyWith(
                color: theme.colorScheme.onSurfaceVariant,
              ),
            ),
            const SizedBox(height: 10),
            if (items.isEmpty)
              Text(
                'Bu grupta kayıtlı kısıtlama yok.',
                style: theme.textTheme.bodySmall?.copyWith(
                  fontStyle: FontStyle.italic,
                  color: theme.colorScheme.onSurfaceVariant,
                ),
              )
            else
              for (final item in items)
                Padding(
                  padding: const EdgeInsets.only(top: 6),
                  child: Row(
                    children: [
                      Expanded(
                        child: Column(
                          crossAxisAlignment: CrossAxisAlignment.start,
                          children: [
                            Text(
                              item.displayName,
                              style: theme.textTheme.bodyMedium?.copyWith(
                                fontWeight: FontWeight.w600,
                              ),
                            ),
                            Text(
                              item.warnTraces
                                  ? 'İz / çapraz bulaşma uyarısı açık'
                                  : 'Yalnızca doğrudan içerik kontrolü',
                              style: theme.textTheme.bodySmall?.copyWith(
                                color: theme.colorScheme.onSurfaceVariant,
                              ),
                            ),
                          ],
                        ),
                      ),
                      IconButton(
                        tooltip: 'İz uyarısını aç/kapat',
                        onPressed: vm.isSaving
                            ? null
                            : () => vm.toggleWarnTraces(item.id),
                        icon: Icon(
                          item.warnTraces
                              ? Icons.notifications_active_outlined
                              : Icons.notifications_off_outlined,
                          size: 20,
                        ),
                      ),
                      IconButton(
                        tooltip: 'Kaldır',
                        onPressed: vm.isSaving
                            ? null
                            : () => vm.removeRestriction(item.id),
                        icon: const Icon(Icons.delete_outline, size: 20),
                      ),
                    ],
                  ),
                ),
          ],
        ),
      ),
    );
  }

  IconData _iconForKind(RestrictionKind kind) => switch (kind) {
    RestrictionKind.allergy => Icons.warning_amber_outlined,
    RestrictionKind.intolerance => Icons.spa_outlined,
    RestrictionKind.medical => Icons.medical_information_outlined,
    RestrictionKind.preference => Icons.tune_outlined,
  };
}

class _AddRestrictionSheet extends StatefulWidget {
  const _AddRestrictionSheet();

  @override
  State<_AddRestrictionSheet> createState() => _AddRestrictionSheetState();
}

class _AddRestrictionSheetState extends State<_AddRestrictionSheet> {
  final TextEditingController _customController = TextEditingController();
  RestrictionKind _selectedKind = RestrictionKind.preference;
  bool _warnTraces = false;

  @override
  void dispose() {
    _customController.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final vm = context.watch<ProfileViewModel>();
    final available = vm.catalog
        .where((option) => !vm.hasCode(option.code))
        .toList();
    final bottomInset = MediaQuery.of(context).viewInsets.bottom;

    return Padding(
      padding: EdgeInsets.fromLTRB(16, 0, 16, 20 + bottomInset),
      child: SingleChildScrollView(
        child: Column(
          mainAxisSize: MainAxisSize.min,
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Text(
              'Katalogdan Kısıtlama Ekle',
              style: Theme.of(context).textTheme.titleMedium?.copyWith(
                fontWeight: FontWeight.w700,
              ),
            ),
            const SizedBox(height: 8),
            if (available.isEmpty)
              const Padding(
                padding: EdgeInsets.symmetric(vertical: 8),
                child: Text('Katalogdaki tüm standart kısıtlamalar eklendi.'),
              )
            else
              Wrap(
                spacing: 8,
                runSpacing: 8,
                children: [
                  for (final option in available)
                    ActionChip(
                      avatar: const Icon(Icons.add, size: 18),
                      label: Text(option.nameTr),
                      onPressed: vm.isSaving
                          ? null
                          : () async {
                              final navigator = Navigator.of(context);
                              final ok = await vm.addFromCatalog(
                                option: option,
                                kind: option.defaultKind,
                                warnTraces:
                                    option.defaultKind ==
                                        RestrictionKind.allergy ||
                                    option.defaultKind ==
                                        RestrictionKind.medical,
                              );
                              if (ok) navigator.pop();
                            },
                    ),
                ],
              ),
            const Divider(height: 28),
            Text(
              'Özel İçerik Kısıtlaması Ekle',
              style: Theme.of(context).textTheme.titleMedium?.copyWith(
                fontWeight: FontWeight.w700,
              ),
            ),
            const SizedBox(height: 8),
            TextField(
              controller: _customController,
              decoration: const InputDecoration(
                labelText: 'Kaçınmak istediğiniz içerik (ör. tarçın, soya)',
              ),
            ),
            const SizedBox(height: 12),
            DropdownButtonFormField<RestrictionKind>(
              initialValue: _selectedKind,
              decoration: const InputDecoration(labelText: 'Kısıtlama türü'),
              items: [
                for (final kind in RestrictionKind.values)
                  DropdownMenuItem(value: kind, child: Text(kind.labelTr)),
              ],
              onChanged: (value) {
                if (value != null) {
                  setState(() => _selectedKind = value);
                }
              },
            ),
            SwitchListTile(
              contentPadding: EdgeInsets.zero,
              title: const Text('Çapraz bulaşma / iz uyarısı göster'),
              value: _warnTraces,
              onChanged: (value) => setState(() => _warnTraces = value),
            ),
            const SizedBox(height: 8),
            SizedBox(
              width: double.infinity,
              child: FilledButton(
                onPressed: vm.isSaving
                    ? null
                    : () async {
                        if (_customController.text.trim().isEmpty) return;
                        final navigator = Navigator.of(context);
                        final ok = await vm.addCustomTerm(
                          term: _customController.text,
                          kind: _selectedKind,
                          warnTraces: _warnTraces,
                        );
                        if (ok) navigator.pop();
                      },
                child: const Text('Özel Kısıtlamayı Ekle'),
              ),
            ),
          ],
        ),
      ),
    );
  }
}
