import 'package:flutter/material.dart';
import 'package:provider/provider.dart';

import '../../core/widgets/empty_view.dart';
import '../../models/enums.dart';
import '../../models/user_restriction.dart';
import 'profile_view_model.dart';

/// Kullanıcının beslenme kısıtlamalarını 4 ayrı kategoride yönettiği ekran.
///
/// Aşama 1'de değişiklikler yalnızca bellek içi sahte veride tutulur;
/// Aşama 4'te Supabase Auth + açık rıza + backend API'sine bağlanacak.
class ProfileScreen extends StatelessWidget {
  const ProfileScreen({super.key});

  @override
  Widget build(BuildContext context) {
    // context.watch sayesinde ViewModel her değiştiğinde bu ekran yenilenir.
    final vm = context.watch<ProfileViewModel>();
    final theme = Theme.of(context);

    return Scaffold(
      appBar: AppBar(
        title: const Text('Beslenme Profilim'),
        actions: [
          IconButton(
            tooltip: 'Kısıtlama ekle',
            onPressed: () => _showAddRestrictionSheet(context),
            icon: const Icon(Icons.add),
          ),
        ],
      ),
      body: ListView(
        padding: const EdgeInsets.fromLTRB(16, 8, 16, 88),
        children: [
          // KVKK ve veri minimizasyonu bilgilendirme kutusu.
          Card(
            child: Padding(
              padding: const EdgeInsets.all(14),
              child: Row(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Icon(
                    Icons.privacy_tip_outlined,
                    color: theme.colorScheme.primary,
                  ),
                  const SizedBox(width: 12),
                  Expanded(
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        Text(
                          'Gizlilik ve Veri Minimizasyonu',
                          style: theme.textTheme.titleSmall?.copyWith(
                            fontWeight: FontWeight.w700,
                          ),
                        ),
                        const SizedBox(height: 4),
                        Text(
                          'Yalnızca ürün değerlendirmesi için gereken kısıtlama '
                          'türleri istenir; gereksiz sağlık bilgisi toplanmaz. '
                          'Aşama 1 önizlemesinde veriler cihaz belleğinde geçici '
                          'tutulur.',
                          style: theme.textTheme.bodySmall?.copyWith(
                            color: theme.colorScheme.onSurfaceVariant,
                          ),
                        ),
                      ],
                    ),
                  ),
                ],
              ),
            ),
          ),
          const SizedBox(height: 16),

          if (vm.restrictions.isEmpty)
            EmptyView(
              icon: Icons.person_outline,
              title: 'Henüz kısıtlama eklenmedi',
              message:
                  'Alerji, intolerans veya beslenme tercihlerinizi ekleyerek '
                  'ürünleri size özel değerlendirebilirsiniz.',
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
                Icon(_iconForKind(kind), size: 20, color: theme.colorScheme.primary),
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
                      onPressed: () {
                        vm.addFromCatalog(
                          option: option,
                          kind: option.defaultKind,
                          warnTraces:
                              option.defaultKind == RestrictionKind.allergy ||
                              option.defaultKind == RestrictionKind.medical,
                        );
                        Navigator.of(context).pop();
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
                onPressed: () {
                  if (_customController.text.trim().isEmpty) return;
                  vm.addCustomTerm(
                    term: _customController.text,
                    kind: _selectedKind,
                    warnTraces: _warnTraces,
                  );
                  Navigator.of(context).pop();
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
