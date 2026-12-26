import 'package:flutter/material.dart';
import 'package:provider/provider.dart';

import '../../config/theme.dart';
import '../../core/widgets/foodwise_logo.dart';
import '../../data/restriction_catalog.dart';
import '../../models/avatar_option.dart';
import '../../models/enums.dart';
import '../../models/user_restriction.dart';
import '../../services/profile_photo_picker.dart';
import '../profile/profile_view_model.dart';

/// Uygulama ilk kez açıldığında çalışan 2 adımlı yerel profil kurulumu.
///
/// Hesap, e-posta veya şifre istemez:
/// - Adım 1: Profil ismi, profil resmi (avatar) ve alerjen maddeler.
/// - Adım 2: Çölyak / Laktoz İntoleransı gibi hastalık kaynaklı kısıtlamalar,
///   isteğe bağlı beslenme tercihleri ve yerel gizlilik bilgilendirmesi.
class OnboardingScreen extends StatefulWidget {
  const OnboardingScreen({super.key});

  @override
  State<OnboardingScreen> createState() => _OnboardingScreenState();
}

class _OnboardingScreenState extends State<OnboardingScreen> {
  final TextEditingController _nameController = TextEditingController();
  final TextEditingController _customAllergenController =
      TextEditingController();

  int _step = 0; // 0 = Profil & Alerjenler, 1 = Hastalıklar & Tercihler
  String _selectedAvatarId = AvatarOption.presets.first.id;
  String? _customPhotoBase64;
  String? _photoError;
  final Set<String> _selectedAllergenCodes = <String>{};
  final List<String> _customAllergens = <String>[];

  bool _hasCeliac = false;
  bool _hasLactoseIntolerance = false;
  final Set<String> _selectedPreferenceCodes = <String>{};
  bool _privacyAcknowledged = false;

  String? _nameError;
  bool _isSaving = false;

  @override
  void dispose() {
    _nameController.dispose();
    _customAllergenController.dispose();
    super.dispose();
  }

  void _addCustomAllergen() {
    final cleaned = _customAllergenController.text.trim();
    if (cleaned.isEmpty) return;
    final alreadyExists = _customAllergens.any(
      (item) => item.toLowerCase() == cleaned.toLowerCase(),
    );
    if (!alreadyExists) {
      setState(() {
        _customAllergens.add(cleaned);
        _customAllergenController.clear();
      });
    } else {
      _customAllergenController.clear();
    }
  }

  Future<void> _pickProfilePhoto() async {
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

  void _goToStepTwo() {
    if (_nameController.text.trim().isEmpty) {
      setState(() => _nameError = 'Lütfen bir profil ismi girin.');
      return;
    }
    setState(() {
      _nameError = null;
      _step = 1;
    });
  }

  Future<void> _completeSetup() async {
    if (!_privacyAcknowledged) return;

    setState(() => _isSaving = true);

    final restrictions = <UserRestriction>[];
    var idCounter = 1;

    // 1. Adım 1'de seçilen standart alerjenler (çölyak seçildiyse gluten
    //    aşağıda 'medical' olarak tekil eklenir, çift kayıt oluşmaz).
    for (final option in RestrictionCatalog.allergens) {
      if (!_selectedAllergenCodes.contains(option.code)) continue;
      if (option.code == 'gluten' && _hasCeliac) continue;
      restrictions.add(
        UserRestriction(
          id: 'loc-${idCounter++}',
          restrictionCode: option.code,
          displayName: option.nameTr,
          kind: RestrictionKind.allergy,
          warnTraces: true,
        ),
      );
    }

    // 2. Özel girilen alerjenler
    for (final term in _customAllergens) {
      restrictions.add(
        UserRestriction(
          id: 'loc-${idCounter++}',
          customTerm: term,
          displayName: term,
          kind: RestrictionKind.allergy,
          warnTraces: true,
        ),
      );
    }

    // 3. Adım 2: Hastalık kaynaklı / intolerans kısıtlamaları
    if (_hasCeliac) {
      restrictions.add(
        UserRestriction(
          id: 'loc-${idCounter++}',
          restrictionCode: RestrictionCatalog.celiacGluten.code,
          displayName: RestrictionCatalog.celiacGluten.nameTr,
          kind: RestrictionKind.medical,
          warnTraces: true,
        ),
      );
    }
    if (_hasLactoseIntolerance) {
      restrictions.add(
        UserRestriction(
          id: 'loc-${idCounter++}',
          restrictionCode: RestrictionCatalog.lactoseIntolerance.code,
          displayName: RestrictionCatalog.lactoseIntolerance.nameTr,
          kind: RestrictionKind.intolerance,
          warnTraces: false,
        ),
      );
    }

    // 4. İsteğe bağlı beslenme tercihleri
    for (final pref in RestrictionCatalog.preferences) {
      if (!_selectedPreferenceCodes.contains(pref.code)) continue;
      restrictions.add(
        UserRestriction(
          id: 'loc-${idCounter++}',
          restrictionCode: pref.code,
          displayName: pref.nameTr,
          kind: RestrictionKind.preference,
          warnTraces: false,
        ),
      );
    }

    await context.read<ProfileViewModel>().completeOnboarding(
      displayName: _nameController.text.trim(),
      avatarId: _selectedAvatarId,
      customPhotoBase64: _customPhotoBase64,
      restrictions: restrictions,
    );

    if (mounted) {
      setState(() => _isSaving = false);
    }
  }

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);

    return Scaffold(
      appBar: AppBar(
        title: Text(
          _step == 0
              ? 'Profilini Oluştur (1/2)'
              : 'Hastalık ve Tercihler (2/2)',
        ),
        leading: _step == 1
            ? IconButton(
                tooltip: 'Önceki adım',
                onPressed: _isSaving ? null : () => setState(() => _step = 0),
                icon: const Icon(Icons.arrow_back),
              )
            : null,
        bottom: PreferredSize(
          preferredSize: const Size.fromHeight(4),
          child: LinearProgressIndicator(value: _step == 0 ? 0.5 : 1.0),
        ),
      ),
      body: SafeArea(
        child: _step == 0 ? _buildStepOne(theme) : _buildStepTwo(theme),
      ),
    );
  }

  Widget _buildStepOne(ThemeData theme) {
    final accent = AppTheme.accentFor(context);
    return ListView(
      key: const ValueKey('onboarding_step_1'),
      padding: const EdgeInsets.fromLTRB(20, 20, 20, 32),
      children: [
        Row(
          children: [
            const FoodLensLogoMark(size: 48, showShadow: true),
            const SizedBox(width: 14),
            Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text(
                  'FOOD INTELLIGENCE',
                  style: theme.textTheme.labelSmall?.copyWith(
                    color: accent,
                    fontWeight: FontWeight.w700,
                    letterSpacing: 1.1,
                  ),
                ),
                const SizedBox(height: 2),
                Text(
                  'FoodLens\'e Hoş Geldin',
                  style: theme.textTheme.headlineSmall?.copyWith(
                    fontWeight: FontWeight.w700,
                  ),
                ),
              ],
            ),
          ],
        ),
        const SizedBox(height: 12),
        Text(
          'Hesap açmana gerek yok. Profil bilgilerin yalnızca bu cihazda '
          'saklanır; ürünleri sana özel değerlendirebilmemiz için kısa bir '
          'kurulum yapalım.',
          style: theme.textTheme.bodyMedium?.copyWith(
            color: theme.colorScheme.onSurfaceVariant,
          ),
        ),
        const SizedBox(height: 20),

        // Profil ismi
        TextField(
          controller: _nameController,
          textCapitalization: TextCapitalization.words,
          onChanged: (_) {
            if (_nameError != null) {
              setState(() => _nameError = null);
            }
          },
          decoration: InputDecoration(
            labelText: 'Profil İsmin',
            hintText: 'Örn. Eylül',
            errorText: _nameError,
            prefixIcon: const Icon(Icons.person_outline),
          ),
        ),
        const SizedBox(height: 20),

        // Profil resmi (galeri fotoğrafı veya hazır avatarlar)
        Text(
          'Profil Resmi Seç',
          style: theme.textTheme.titleMedium?.copyWith(
            fontWeight: FontWeight.w700,
          ),
        ),
        const SizedBox(height: 4),
        Text(
          'Galeriden fotoğraf seçebilir veya hazır avatarlardan birini '
          'kullanabilirsin. Fotoğrafın yalnızca bu cihazda saklanır.',
          style: theme.textTheme.bodySmall?.copyWith(
            color: theme.colorScheme.onSurfaceVariant,
          ),
        ),
        const SizedBox(height: 12),
        Row(
          children: [
            ProfileAvatar(
              avatarId: _selectedAvatarId,
              customPhotoBase64: _customPhotoBase64,
              radius: 28,
              selected: _customPhotoBase64 != null,
            ),
            const SizedBox(width: 12),
            Expanded(
              child: Wrap(
                spacing: 8,
                runSpacing: 8,
                children: [
                  FilledButton.tonalIcon(
                    onPressed: _pickProfilePhoto,
                    icon: const Icon(Icons.photo_library_outlined, size: 18),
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
        const SizedBox(height: 12),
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
                child: Column(
                  mainAxisSize: MainAxisSize.min,
                  children: [
                    ProfileAvatar(
                      avatarId: avatar.id,
                      radius: 26,
                      selected:
                          _customPhotoBase64 == null &&
                          _selectedAvatarId == avatar.id,
                    ),
                    const SizedBox(height: 4),
                    Text(
                      avatar.labelTr,
                      style: theme.textTheme.labelSmall?.copyWith(
                        fontWeight:
                            _customPhotoBase64 == null &&
                                _selectedAvatarId == avatar.id
                            ? FontWeight.w700
                            : FontWeight.w400,
                      ),
                    ),
                  ],
                ),
              ),
          ],
        ),
        const SizedBox(height: 24),

        // Alerjen maddeler
        Text(
          'Alerjin Olan Maddeler',
          style: theme.textTheme.titleMedium?.copyWith(
            fontWeight: FontWeight.w700,
          ),
        ),
        const SizedBox(height: 4),
        Text(
          'Alerjin yoksa boş bırakıp devam edebilirsin. Seçtiğin alerjenlerde '
          'çapraz bulaşma / iz uyarısı otomatik açılır.',
          style: theme.textTheme.bodySmall?.copyWith(
            color: theme.colorScheme.onSurfaceVariant,
          ),
        ),
        const SizedBox(height: 10),
        Wrap(
          spacing: 8,
          runSpacing: 8,
          children: [
            for (final option in RestrictionCatalog.allergens)
              FilterChip(
                label: Text(option.nameTr),
                selected: _selectedAllergenCodes.contains(option.code),
                onSelected: (selected) {
                  setState(() {
                    if (selected) {
                      _selectedAllergenCodes.add(option.code);
                    } else {
                      _selectedAllergenCodes.remove(option.code);
                    }
                  });
                },
              ),
          ],
        ),
        const SizedBox(height: 16),

        // Özel alerjen ekleme
        Row(
          children: [
            Expanded(
              child: TextField(
                controller: _customAllergenController,
                onSubmitted: (_) => _addCustomAllergen(),
                decoration: const InputDecoration(
                  labelText: 'Listede olmayan alerjen ekle (isteğe bağlı)',
                  hintText: 'Örn. kivi, çilek, tarçın',
                ),
              ),
            ),
            const SizedBox(width: 8),
            FilledButton.tonal(
              onPressed: _addCustomAllergen,
              child: const Text('Ekle'),
            ),
          ],
        ),
        if (_customAllergens.isNotEmpty) ...[
          const SizedBox(height: 10),
          Wrap(
            spacing: 8,
            runSpacing: 6,
            children: [
              for (final term in _customAllergens)
                InputChip(
                  label: Text(term),
                  onDeleted: () {
                    setState(() => _customAllergens.remove(term));
                  },
                ),
            ],
          ),
        ],
        const SizedBox(height: 28),

        SizedBox(
          width: double.infinity,
          child: FilledButton.icon(
            onPressed: _goToStepTwo,
            icon: const Icon(Icons.arrow_forward),
            label: const Text('Devam Et (1/2)'),
          ),
        ),
      ],
    );
  }

  Widget _buildStepTwo(ThemeData theme) {
    return ListView(
      key: const ValueKey('onboarding_step_2'),
      padding: const EdgeInsets.fromLTRB(20, 20, 20, 32),
      children: [
        Text(
          'Hastalık ve İntolerans Kısıtlamaları',
          style: theme.textTheme.titleLarge?.copyWith(
            fontWeight: FontWeight.w700,
          ),
        ),
        const SizedBox(height: 6),
        Text(
          'Ürün etiketlerinden güvenilir biçimde kontrol edebildiğimiz tıbbi '
          'beslenme kısıtlamalarını seçebilirsin:',
          style: theme.textTheme.bodyMedium?.copyWith(
            color: theme.colorScheme.onSurfaceVariant,
          ),
        ),
        const SizedBox(height: 14),

        // Çölyak (Glüten)
        Card(
          child: SwitchListTile(
            value: _hasCeliac,
            onChanged: (value) => setState(() => _hasCeliac = value),
            secondary: Icon(
              Icons.medical_information_outlined,
              color: theme.colorScheme.primary,
            ),
            title: const Text(
              'Çölyak (Glüten Kısıtlaması)',
              style: TextStyle(fontWeight: FontWeight.w700),
            ),
            subtitle: const Text(
              'Buğday, arpa, çavdar, yulaf türevleri ve çapraz bulaşma izleri '
              'kontrol edilir.',
            ),
          ),
        ),
        const SizedBox(height: 10),

        // Laktoz İntoleransı
        Card(
          child: SwitchListTile(
            value: _hasLactoseIntolerance,
            onChanged: (value) {
              setState(() => _hasLactoseIntolerance = value);
            },
            secondary: Icon(
              Icons.spa_outlined,
              color: theme.colorScheme.primary,
            ),
            title: const Text(
              'Laktoz İntoleransı',
              style: TextStyle(fontWeight: FontWeight.w700),
            ),
            subtitle: const Text(
              'Süt şekeri (laktoz) içeren süt ve süt bileşenleri kontrol edilir.',
            ),
          ),
        ),
        const SizedBox(height: 10),

        Card(
          child: Padding(
            padding: const EdgeInsets.all(12),
            child: Row(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Icon(
                  Icons.info_outline,
                  size: 18,
                  color: theme.colorScheme.onSurfaceVariant,
                ),
                const SizedBox(width: 8),
                Expanded(
                  child: Text(
                    'Diyabet, tansiyon veya böbrek hastalığı gibi kişisel doz '
                    've doktor takibi gerektiren durumlar yalnızca etiket '
                    'metniyle güvenilir değerlendirilemediği için kapsam '
                    'dışı bırakılmıştır.',
                    style: theme.textTheme.bodySmall?.copyWith(
                      color: theme.colorScheme.onSurfaceVariant,
                    ),
                  ),
                ),
              ],
            ),
          ),
        ),
        const SizedBox(height: 22),

        // Beslenme tercihleri
        Text(
          'Beslenme Tercihleri (İsteğe Bağlı)',
          style: theme.textTheme.titleMedium?.copyWith(
            fontWeight: FontWeight.w700,
          ),
        ),
        const SizedBox(height: 10),
        Wrap(
          spacing: 8,
          runSpacing: 8,
          children: [
            for (final pref in RestrictionCatalog.preferences)
              FilterChip(
                label: Text(pref.nameTr),
                selected: _selectedPreferenceCodes.contains(pref.code),
                onSelected: (selected) {
                  setState(() {
                    if (selected) {
                      _selectedPreferenceCodes.add(pref.code);
                    } else {
                      _selectedPreferenceCodes.remove(pref.code);
                    }
                  });
                },
              ),
          ],
        ),
        const SizedBox(height: 22),

        // Yerel gizlilik ve tıbbi uyarı onayı
        Card(
          child: CheckboxListTile(
            value: _privacyAcknowledged,
            onChanged: (value) {
              setState(() => _privacyAcknowledged = value ?? false);
            },
            title: const Text(
              'Bilgilendirmeyi okudum ve onaylıyorum',
              style: TextStyle(fontWeight: FontWeight.w600),
            ),
            subtitle: const Text(
              'Profilim ve beslenme kısıtlamalarım yalnızca bu cihazda '
              'saklanır, sunucuda hesap tutulmaz. Uygulama tıbbi teşhis veya '
              'tedavi önerisi sunmaz.',
            ),
          ),
        ),
        const SizedBox(height: 20),

        Row(
          children: [
            OutlinedButton(
              onPressed: _isSaving ? null : () => setState(() => _step = 0),
              child: const Text('Geri'),
            ),
            const SizedBox(width: 12),
            Expanded(
              child: FilledButton.icon(
                onPressed: _privacyAcknowledged && !_isSaving
                    ? _completeSetup
                    : null,
                icon: _isSaving
                    ? const SizedBox(
                        width: 18,
                        height: 18,
                        child: CircularProgressIndicator(strokeWidth: 2),
                      )
                    : const Icon(Icons.check_circle_outline),
                label: const Text('Profili Oluştur ve Başla'),
              ),
            ),
          ],
        ),
      ],
    );
  }
}
