import 'package:flutter/foundation.dart';

import '../../data/restriction_catalog.dart';
import '../../models/enums.dart';
import '../../models/local_profile.dart';
import '../../models/user_restriction.dart';
import '../../services/local_profile_storage.dart';

/// Kullanıcının cihaz içi yerel profilini ve beslenme kısıtlamalarını yöneten
/// ViewModel.
///
/// Her değişiklik anında `LocalProfileStorage` (`SharedPreferences`) üzerinden
/// cihaza kaydedilir; kişisel sağlık verisi hiçbir sunucuda hesapla tutulmaz.
class ProfileViewModel extends ChangeNotifier {
  ProfileViewModel({required this.storage}) {
    loadProfile();
  }

  final LocalProfileStorage storage;

  LocalProfile _profile = LocalProfile.empty();
  bool _isLoading = true;
  int _nextLocalId = 1000;

  LocalProfile get profile => _profile;
  bool get isLoading => _isLoading;
  bool get isOnboardingCompleted => _profile.onboardingCompleted;
  String get displayName => _profile.displayName;
  String get avatarId => _profile.avatarId;
  String? get customPhotoBase64 => _profile.customPhotoBase64;

  List<RestrictionOption> get catalog => RestrictionCatalog.all;
  List<UserRestriction> get restrictions =>
      List.unmodifiable(_profile.restrictions);

  List<UserRestriction> byKind(RestrictionKind kind) {
    return _profile.restrictions.where((item) => item.kind == kind).toList();
  }

  bool hasCode(String code) {
    return _profile.restrictions.any((item) => item.restrictionCode == code);
  }

  Future<void> loadProfile() async {
    _isLoading = true;
    notifyListeners();

    _profile = await storage.loadProfile();
    _isLoading = false;
    notifyListeners();
  }

  Future<void> completeOnboarding({
    required String displayName,
    required String avatarId,
    required List<UserRestriction> restrictions,
    String? customPhotoBase64,
  }) async {
    _profile = LocalProfile(
      displayName: displayName.trim(),
      avatarId: avatarId,
      customPhotoBase64: customPhotoBase64,
      onboardingCompleted: true,
      privacyAcknowledged: true,
      restrictions: restrictions,
    );
    await storage.saveProfile(_profile);
    notifyListeners();
  }

  Future<void> updateIdentity({
    required String displayName,
    required String avatarId,
    String? customPhotoBase64,
    bool clearCustomPhoto = false,
  }) async {
    final cleaned = displayName.trim();
    if (cleaned.isEmpty) return;

    _profile = _profile.copyWith(
      displayName: cleaned,
      avatarId: avatarId,
      customPhotoBase64: customPhotoBase64,
      clearCustomPhoto: clearCustomPhoto,
    );
    await storage.saveProfile(_profile);
    notifyListeners();
  }

  Future<void> addFromCatalog({
    required RestrictionOption option,
    required RestrictionKind kind,
    required bool warnTraces,
  }) async {
    if (hasCode(option.code)) return;

    final nextList = [
      ..._profile.restrictions,
      UserRestriction(
        id: 'loc-${_nextLocalId++}',
        restrictionCode: option.code,
        displayName: option.nameTr,
        kind: kind,
        warnTraces: warnTraces,
      ),
    ];
    await _saveRestrictions(nextList);
  }

  Future<void> addCustomTerm({
    required String term,
    required RestrictionKind kind,
    required bool warnTraces,
  }) async {
    final cleaned = term.trim();
    if (cleaned.isEmpty) return;

    final nextList = [
      ..._profile.restrictions,
      UserRestriction(
        id: 'loc-${_nextLocalId++}',
        customTerm: cleaned,
        displayName: cleaned,
        kind: kind,
        warnTraces: warnTraces,
      ),
    ];
    await _saveRestrictions(nextList);
  }

  Future<void> toggleWarnTraces(String id) async {
    final nextList = [
      for (final item in _profile.restrictions)
        if (item.id == id)
          item.copyWith(warnTraces: !item.warnTraces)
        else
          item,
    ];
    await _saveRestrictions(nextList);
  }

  Future<void> removeRestriction(String id) async {
    final nextList = _profile.restrictions
        .where((item) => item.id != id)
        .toList();
    await _saveRestrictions(nextList);
  }

  /// Tüm yerel profil ve kısıtlama verilerini siler ve ilk kuruluma döner.
  Future<void> resetProfile() async {
    await storage.clearProfile();
    _profile = LocalProfile.empty();
    notifyListeners();
  }

  Future<void> _saveRestrictions(List<UserRestriction> nextList) async {
    _profile = _profile.copyWith(restrictions: nextList);
    await storage.saveProfile(_profile);
    notifyListeners();
  }
}
