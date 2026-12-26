import 'package:flutter/material.dart';
import 'package:provider/provider.dart';

import '../../config/router.dart';
import '../../core/widgets/empty_view.dart';
import '../../models/avatar_option.dart';
import '../../models/enums.dart';
import '../../models/user_restriction.dart';
import '../../services/profile_photo_picker.dart';
import '../history/history_view_model.dart';
import '../subscription/entitlement_view_model.dart';
import '../subscription/legal_document_screen.dart';
import '../subscription/paywall_screen.dart';
import 'profile_view_model.dart';

/// Kullanıcının cihazında saklanan yerel profilini ve 4 gruptaki beslenme
/// kısıtlamalarını yönettiği ekran.
class ProfileScreen extends StatelessWidget {
  const ProfileScreen({super.key, this.onOpenSettingsTab});

  final VoidCallback? onOpenSettingsTab;

  @override
  Widget build(BuildContext context) {
    final vm = context.watch<ProfileViewModel>();
    final theme = Theme.of(context);

    return Scaffold(
      appBar: AppBar(
        title: const Text('Beslenme Profilim'),
        actions: [
          if (onOpenSettingsTab != null)
            IconButton(
              tooltip: 'Ayarlar',
              onPressed: onOpenSettingsTab,
              icon: const Icon(Icons.settings_outlined),
            ),
          IconButton(
            tooltip: 'Kısıtlama ekle',
            onPressed: () => _showAddRestrictionSheet(context),
            icon: const Icon(Icons.add),
          ),
        ],
      ),
      body: ListView(
        padding: const EdgeInsets.fromLTRB(20, 10, 20, 96),
        children: [
          // 1. Profil kimlik kartı (Avatar + İsim + Düzenle)
          Card(
            child: Padding(
              padding: const EdgeInsets.all(16),
              child: Row(
                children: [
                  ProfileAvatar(
                    avatarId: vm.avatarId,
                    customPhotoBase64: vm.customPhotoBase64,
                    radius: 28,
                  ),
                  const SizedBox(width: 14),
                  Expanded(
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        Text(
                          vm.displayName.isEmpty
                              ? 'FoodLens Kullanıcısı'
                              : vm.displayName,
                          style: theme.textTheme.titleMedium?.copyWith(
                            fontWeight: FontWeight.w700,
                          ),
                        ),
                        const SizedBox(height: 2),
                        Row(
                          children: [
                            Icon(
                              Icons.phonelink_lock_outlined,
                              size: 14,
                              color: theme.colorScheme.primary,
                            ),
                            const SizedBox(width: 4),
                            Expanded(
                              child: Text(
                                'Yalnızca bu cihazda saklanır',
                                style: theme.textTheme.bodySmall?.copyWith(
                                  color: theme.colorScheme.onSurfaceVariant,
                                ),
                              ),
                            ),
                          ],
                        ),
                      ],
                    ),
                  ),
                  TextButton(
                    onPressed: () => _showEditIdentitySheet(context, vm),
                    child: const Text('Düzenle'),
                  ),
                ],
              ),
            ),
          ),
          const SizedBox(height: 14),

          // 2. Kısıtlamalar (4 ayrı grup)
          if (vm.restrictions.isEmpty)
            EmptyView(
              icon: Icons.playlist_add_outlined,
              title: 'Henüz kısıtlama eklenmedi',
              message:
                  'Alerji, çölyak/intolerans veya beslenme tercihlerinizi '
                  'ekleyerek ürünleri size özel değerlendirebilirsiniz.',
              actionLabel: 'Kısıtlama Ekle',
              onAction: () => _showAddRestrictionSheet(context),
            )
          else
            for (final kind in RestrictionKind.values) ...[
              _RestrictionGroupSection(
                kind: kind,
                items: vm.byKind(kind),
              ),
              const SizedBox(height: 12),
            ],

          const SizedBox(height: 12),

          // 3. Abonelik, Apple ile Giriş ve Yasal Bilgiler (Faz 4)
          const _AccountAndSubscriptionCard(),
          const SizedBox(height: 12),

          // 4. Gizlilik ve yerel veriyi sıfırlama
          Card(
            child: Padding(
              padding: const EdgeInsets.all(14),
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Text(
                    'Gizlilik ve Yerel Veri Kontrolü',
                    style: theme.textTheme.titleSmall?.copyWith(
                      fontWeight: FontWeight.w700,
                    ),
                  ),
                  const SizedBox(height: 4),
                  Text(
                    'Profil adınız, avatarınız, alerjileriniz ve tüm beslenme '
                    'kısıtlamalarınız yalnızca bu cihazda tutulur; yapay zekâya '
                    'veya sunucu veritabanına sağlık veriniz gönderilmez.',
                    style: theme.textTheme.bodySmall?.copyWith(
                      color: theme.colorScheme.onSurfaceVariant,
                    ),
                  ),
                  const SizedBox(height: 12),
                  SizedBox(
                    width: double.infinity,
                    child: OutlinedButton.icon(
                      style: OutlinedButton.styleFrom(
                        foregroundColor: theme.colorScheme.error,
                      ),
                      onPressed: () => _confirmResetProfile(context, vm),
                      icon: const Icon(Icons.restart_alt, size: 18),
                      label: const Text('Yerel Profili Sıfırla ve Yeniden Kur'),
                    ),
                  ),
                ],
              ),
            ),
          ),
        ],
      ),
      floatingActionButton: FloatingActionButton.extended(
        onPressed: () => _showAddRestrictionSheet(context),
        icon: const Icon(Icons.add),
        label: const Text('Kısıtlama Ekle'),
      ),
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

  Future<void> _showEditIdentitySheet(
    BuildContext context,
    ProfileViewModel vm,
  ) async {
    await showModalBottomSheet<void>(
      context: context,
      isScrollControlled: true,
      showDragHandle: true,
      builder: (_) => _EditIdentitySheet(
        initialName: vm.displayName,
        initialAvatarId: vm.avatarId,
        initialCustomPhotoBase64: vm.customPhotoBase64,
      ),
    );
  }

  Future<void> _confirmResetProfile(
    BuildContext context,
    ProfileViewModel vm,
  ) async {
    final confirmed = await showDialog<bool>(
      context: context,
      builder: (dialogContext) => AlertDialog(
        title: const Text('Profili sıfırla?'),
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
}

class _EditIdentitySheet extends StatefulWidget {
  const _EditIdentitySheet({
    required this.initialName,
    required this.initialAvatarId,
    this.initialCustomPhotoBase64,
  });

  final String initialName;
  final String initialAvatarId;
  final String? initialCustomPhotoBase64;

  @override
  State<_EditIdentitySheet> createState() => _EditIdentitySheetState();
}

class _EditIdentitySheetState extends State<_EditIdentitySheet> {
  late final TextEditingController _nameController;
  late String _selectedAvatarId;
  String? _customPhotoBase64;
  String? _photoError;

  @override
  void initState() {
    super.initState();
    _nameController = TextEditingController(text: widget.initialName);
    _selectedAvatarId = widget.initialAvatarId;
    _customPhotoBase64 = widget.initialCustomPhotoBase64;
  }

  @override
  void dispose() {
    _nameController.dispose();
    super.dispose();
  }

  Future<void> _pickPhoto() async {
    try {
      final picker = context.read<ProfilePhotoPicker>();
      final encoded = await picker.pickAsBase64();
      if (!mounted || encoded == null) return;
      setState(() {
        _customPhotoBase64 = encoded;
        _photoError = null;
      });
    } on ProfilePhotoException catch (e) {
      if (!mounted) return;
      setState(() => _photoError = e.message);
    }
  }

  @override
  Widget build(BuildContext context) {
    final bottomInset = MediaQuery.of(context).viewInsets.bottom;
    final theme = Theme.of(context);

    return Padding(
      padding: EdgeInsets.fromLTRB(16, 0, 16, 20 + bottomInset),
      child: SingleChildScrollView(
        child: Column(
          mainAxisSize: MainAxisSize.min,
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Text(
              'Profil Bilgilerini Düzenle',
              style: theme.textTheme.titleMedium?.copyWith(
                fontWeight: FontWeight.w700,
              ),
            ),
            const SizedBox(height: 12),
            TextField(
              controller: _nameController,
              textCapitalization: TextCapitalization.words,
              decoration: const InputDecoration(labelText: 'Profil İsmi'),
            ),
            const SizedBox(height: 14),
            Row(
              children: [
                ProfileAvatar(
                  avatarId: _selectedAvatarId,
                  customPhotoBase64: _customPhotoBase64,
                  radius: 26,
                  selected: _customPhotoBase64 != null,
                ),
                const SizedBox(width: 12),
                Expanded(
                  child: Wrap(
                    spacing: 8,
                    runSpacing: 8,
                    children: [
                      FilledButton.tonalIcon(
                        onPressed: _pickPhoto,
                        icon: const Icon(
                          Icons.photo_library_outlined,
                          size: 18,
                        ),
                        label: Text(
                          _customPhotoBase64 == null
                              ? 'Galeriden Fotoğraf Seç'
                              : 'Fotoğrafı Değiştir',
                        ),
                      ),
                      if (_customPhotoBase64 != null)
                        TextButton.icon(
                          onPressed: () {
                            setState(() {
                              _customPhotoBase64 = null;
                              _photoError = null;
                            });
                          },
                          icon: const Icon(Icons.close, size: 16),
                          label: const Text('Kaldır'),
                        ),
                    ],
                  ),
                ),
              ],
            ),
            if (_photoError != null) ...[
              const SizedBox(height: 6),
              Text(
                _photoError!,
                style: theme.textTheme.bodySmall?.copyWith(
                  color: theme.colorScheme.error,
                ),
              ),
            ],
            const SizedBox(height: 14),
            Wrap(
              spacing: 12,
              runSpacing: 12,
              children: [
                for (final avatar in AvatarOption.presets)
                  GestureDetector(
                    onTap: () => setState(() {
                      _selectedAvatarId = avatar.id;
                      _customPhotoBase64 = null;
                      _photoError = null;
                    }),
                    child: ProfileAvatar(
                      avatarId: avatar.id,
                      radius: 24,
                      selected:
                          _customPhotoBase64 == null &&
                          _selectedAvatarId == avatar.id,
                    ),
                  ),
              ],
            ),
            const SizedBox(height: 18),
            SizedBox(
              width: double.infinity,
              child: FilledButton(
                onPressed: () async {
                  if (_nameController.text.trim().isEmpty) return;
                  final navigator = Navigator.of(context);
                  await context.read<ProfileViewModel>().updateIdentity(
                    displayName: _nameController.text,
                    avatarId: _selectedAvatarId,
                    customPhotoBase64: _customPhotoBase64,
                    clearCustomPhoto: _customPhotoBase64 == null,
                  );
                  navigator.pop();
                },
                child: const Text('Kaydet'),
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
                        onPressed: () => vm.toggleWarnTraces(item.id),
                        icon: Icon(
                          item.warnTraces
                              ? Icons.notifications_active_outlined
                              : Icons.notifications_off_outlined,
                          size: 20,
                        ),
                      ),
                      IconButton(
                        tooltip: 'Kaldır',
                        onPressed: () => vm.removeRestriction(item.id),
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
                      onPressed: () async {
                        final navigator = Navigator.of(context);
                        await vm.addFromCatalog(
                          option: option,
                          kind: option.defaultKind,
                          warnTraces:
                              option.defaultKind == RestrictionKind.allergy ||
                              option.defaultKind == RestrictionKind.medical,
                        );
                        navigator.pop();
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
                labelText: 'Kaçınmak istediğiniz içerik (ör. tarçın, kivi)',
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
                onPressed: () async {
                  if (_customController.text.trim().isEmpty) return;
                  final navigator = Navigator.of(context);
                  await vm.addCustomTerm(
                    term: _customController.text,
                    kind: _selectedKind,
                    warnTraces: _warnTraces,
                  );
                  navigator.pop();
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

/// Faz 4: Abonelik, haftalık kota, Apple ile Giriş, Yasal Belgeler ve
/// Apple App Store Review zorunluluğu "Hesabımı Kalıcı Sil" kartı.
class _AccountAndSubscriptionCard extends StatelessWidget {
  const _AccountAndSubscriptionCard();

  @override
  Widget build(BuildContext context) {
    final entVm = context.watch<EntitlementViewModel>();
    final profileVm = context.read<ProfileViewModel>();
    final theme = Theme.of(context);
    final q = entVm.quota;

    return Card(
      child: Padding(
        padding: const EdgeInsets.all(14),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Row(
              children: [
                Icon(
                  entVm.isPro
                      ? Icons.workspace_premium
                      : Icons.auto_awesome_outlined,
                  size: 20,
                  color: theme.colorScheme.primary,
                ),
                const SizedBox(width: 8),
                Expanded(
                  child: Text(
                    entVm.isPro ? 'FoodLens Pro Aktif' : 'Abonelik ve Hesap',
                    style: theme.textTheme.titleSmall?.copyWith(
                      fontWeight: FontWeight.w700,
                    ),
                  ),
                ),
                Chip(
                  visualDensity: VisualDensity.compact,
                  label: Text(entVm.shortBadgeLabel),
                ),
              ],
            ),
            const SizedBox(height: 6),
            Text(
              entVm.isPro
                  ? 'Sınırsız Akıllı Vision OCR ve 2 ürün karşılaştırma aktif.'
                  : 'Ücretsiz planda haftalık ${q.weeklyLimit} akıllı işlem '
                        'hakkınız bulunur (kalan: ${q.remainingThisWeek}). '
                        'Barkod tarama ve cihaz içi analiz her zaman sınırsızdır.',
              style: theme.textTheme.bodySmall?.copyWith(
                color: theme.colorScheme.onSurfaceVariant,
              ),
            ),
            if (entVm.isSignedIn) ...[
              const SizedBox(height: 6),
              Text(
                'Oturum açık${entVm.authSession?.email != null ? ' · ${entVm.authSession!.email}' : ' (Apple Hesabı)'}',
                style: theme.textTheme.bodySmall?.copyWith(
                  color: theme.colorScheme.primary,
                  fontWeight: FontWeight.w600,
                ),
              ),
            ],
            if (entVm.errorMessage != null) ...[
              const SizedBox(height: 8),
              Text(
                entVm.errorMessage!,
                style: theme.textTheme.bodySmall?.copyWith(
                  color: theme.colorScheme.error,
                ),
              ),
            ] else if (entVm.statusMessage != null) ...[
              const SizedBox(height: 8),
              Text(
                entVm.statusMessage!,
                style: theme.textTheme.bodySmall?.copyWith(
                  color: theme.colorScheme.primary,
                ),
              ),
            ],
            const SizedBox(height: 12),
            SizedBox(
              width: double.infinity,
              child: FilledButton.icon(
                onPressed: () => showPaywallScreen(context),
                icon: Icon(
                  entVm.isPro
                      ? Icons.workspace_premium_outlined
                      : Icons.rocket_launch_outlined,
                  size: 18,
                ),
                label: Text(
                  entVm.isPro
                      ? 'Abonelik ve Kota Detayları'
                      : 'FoodLens Pro\'ya Geç',
                ),
              ),
            ),
            const SizedBox(height: 8),
            if (!entVm.isSignedIn)
              SizedBox(
                width: double.infinity,
                child: OutlinedButton.icon(
                  onPressed: entVm.isBusy ? null : entVm.signInWithApple,
                  icon: const Icon(Icons.apple, size: 20),
                  label: const Text('Apple ile Giriş Yap'),
                ),
              )
            else ...[
              Row(
                children: [
                  Expanded(
                    child: OutlinedButton.icon(
                      onPressed: entVm.isBusy ? null : entVm.restorePurchases,
                      icon: const Icon(Icons.restore, size: 17),
                      label: const Text('Geri Yükle'),
                    ),
                  ),
                  const SizedBox(width: 8),
                  Expanded(
                    child: OutlinedButton.icon(
                      onPressed: entVm.isBusy ? null : entVm.signOut,
                      icon: const Icon(Icons.logout, size: 17),
                      label: const Text('Çıkış Yap'),
                    ),
                  ),
                ],
              ),
              const SizedBox(height: 8),
              SizedBox(
                width: double.infinity,
                child: TextButton.icon(
                  style: TextButton.styleFrom(
                    foregroundColor: theme.colorScheme.error,
                  ),
                  onPressed: entVm.isBusy
                      ? null
                      : () => _confirmDeleteAccount(
                          context,
                          entVm: entVm,
                          profileVm: profileVm,
                        ),
                  icon: const Icon(Icons.delete_forever_outlined, size: 18),
                  label: const Text('Hesabımı Kalıcı Sil'),
                ),
              ),
            ],
            const Divider(height: 20),
            Wrap(
              spacing: 8,
              runSpacing: 4,
              children: [
                TextButton(
                  onPressed: () => Navigator.of(context).pushNamed(
                    AppRoutes.legalDocument,
                    arguments: LegalDocumentArgs(
                      type: LegalDocumentType.privacyPolicy,
                      url: entVm.status.privacyUrl,
                    ),
                  ),
                  child: const Text('Gizlilik Politikası'),
                ),
                TextButton(
                  onPressed: () => Navigator.of(context).pushNamed(
                    AppRoutes.legalDocument,
                    arguments: LegalDocumentArgs(
                      type: LegalDocumentType.termsOfUse,
                      url: entVm.status.termsUrl,
                    ),
                  ),
                  child: const Text('Kullanım Koşulları (EULA)'),
                ),
              ],
            ),
          ],
        ),
      ),
    );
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
            content: Text('Hesabınız ve tüm yerel verileriniz kalıcı olarak silindi.'),
          ),
        );
      }
    }
  }
}
