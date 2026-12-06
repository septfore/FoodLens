import 'package:flutter/foundation.dart';

import '../../core/api_exception.dart';
import '../../models/enums.dart';
import '../../models/user_profile.dart';
import '../../models/user_restriction.dart';
import '../../repositories/profile_repository.dart';
import '../../services/auth_service.dart';

/// Profil ekranının yaşam döngüsü durumları.
enum ProfileViewState { signedOut, loading, loaded, error }

/// Kullanıcının kalıcı profilini, KVKK açık rıza durumunu ve kısıtlamalarını
/// backend (`FastAPI → Supabase PostgreSQL`) üzerinden yöneten ViewModel.
class ProfileViewModel extends ChangeNotifier {
  ProfileViewModel({
    required this.authService,
    required this.repository,
  }) {
    authService.addListener(_onAuthChanged);
    _syncWithAuth();
  }

  final AuthService authService;
  final ProfileRepository repository;

  ProfileViewState _state = ProfileViewState.signedOut;
  UserProfile? _profile;
  List<RestrictionOption> _catalog = const <RestrictionOption>[];
  String? _errorMessage;
  String? _actionError;
  bool _isSaving = false;
  String? _loadedUserId;

  ProfileViewState get state => _state;
  UserProfile? get profile => _profile;
  List<RestrictionOption> get catalog => List.unmodifiable(_catalog);
  List<UserRestriction> get restrictions =>
      List.unmodifiable(_profile?.restrictions ?? const <UserRestriction>[]);
  bool get hasHealthConsent => _profile?.hasHealthConsent ?? false;
  bool get isAuthenticated => authService.isAuthenticated;
  String? get userEmail => _profile?.email ?? authService.userEmail;
  String? get errorMessage => _errorMessage;
  String? get actionError => _actionError;
  bool get isSaving => _isSaving;

  List<UserRestriction> byKind(RestrictionKind kind) {
    return restrictions.where((item) => item.kind == kind).toList();
  }

  bool hasCode(String code) {
    return restrictions.any((item) => item.restrictionCode == code);
  }

  void clearActionError() {
    _actionError = null;
  }

  void _onAuthChanged() {
    _syncWithAuth();
  }

  void _syncWithAuth() {
    if (!authService.isAuthenticated) {
      _loadedUserId = null;
      _profile = null;
      _catalog = const <RestrictionOption>[];
      _errorMessage = null;
      _actionError = null;
      _state = ProfileViewState.signedOut;
      notifyListeners();
      return;
    }

    if (_loadedUserId != authService.userId ||
        _state == ProfileViewState.signedOut) {
      loadProfile();
    }
  }

  Future<void> loadProfile() async {
    if (!authService.isAuthenticated) {
      _state = ProfileViewState.signedOut;
      notifyListeners();
      return;
    }

    _state = ProfileViewState.loading;
    _errorMessage = null;
    _actionError = null;
    notifyListeners();

    try {
      final results = await Future.wait([
        repository.fetchProfile(),
        repository.listCatalog(),
      ]);
      _profile = results[0] as UserProfile;
      _catalog = results[1] as List<RestrictionOption>;
      _loadedUserId = authService.userId;
      _state = ProfileViewState.loaded;
    } on ApiException catch (e) {
      _errorMessage = e.message;
      _state = ProfileViewState.error;
    } catch (_) {
      _errorMessage = 'Profil bilgileri yüklenemedi.';
      _state = ProfileViewState.error;
    }

    notifyListeners();
  }

  Future<bool> setHealthConsent({required bool granted}) async {
    _isSaving = true;
    _actionError = null;
    notifyListeners();

    try {
      _profile = await repository.updateHealthConsent(granted: granted);
      return true;
    } on ApiException catch (e) {
      _actionError = e.message;
      return false;
    } catch (_) {
      _actionError = 'Açık rıza durumu güncellenemedi.';
      return false;
    } finally {
      _isSaving = false;
      notifyListeners();
    }
  }

  Future<bool> addFromCatalog({
    required RestrictionOption option,
    required RestrictionKind kind,
    required bool warnTraces,
  }) async {
    if (hasCode(option.code)) return true;

    final nextList = [
      ...restrictions,
      UserRestriction(
        id: 'pending',
        restrictionCode: option.code,
        displayName: option.nameTr,
        kind: kind,
        warnTraces: warnTraces,
      ),
    ];
    return _persistRestrictions(nextList);
  }

  Future<bool> addCustomTerm({
    required String term,
    required RestrictionKind kind,
    required bool warnTraces,
  }) async {
    final cleaned = term.trim();
    if (cleaned.isEmpty) return false;

    final nextList = [
      ...restrictions,
      UserRestriction(
        id: 'pending',
        customTerm: cleaned,
        displayName: cleaned,
        kind: kind,
        warnTraces: warnTraces,
      ),
    ];
    return _persistRestrictions(nextList);
  }

  Future<bool> toggleWarnTraces(String id) async {
    final nextList = [
      for (final item in restrictions)
        if (item.id == id)
          item.copyWith(warnTraces: !item.warnTraces)
        else
          item,
    ];
    return _persistRestrictions(nextList);
  }

  Future<bool> removeRestriction(String id) async {
    final nextList = restrictions.where((item) => item.id != id).toList();
    return _persistRestrictions(nextList);
  }

  Future<bool> deleteAccount() async {
    _isSaving = true;
    _actionError = null;
    notifyListeners();

    try {
      await repository.deleteAccount();
      await authService.signOut();
      return true;
    } on ApiException catch (e) {
      _actionError = e.message;
      return false;
    } catch (_) {
      _actionError = 'Hesap silinirken bir hata oluştu.';
      return false;
    } finally {
      _isSaving = false;
      notifyListeners();
    }
  }

  Future<void> signOut() async {
    await authService.signOut();
  }

  Future<bool> _persistRestrictions(List<UserRestriction> nextList) async {
    _isSaving = true;
    _actionError = null;
    notifyListeners();

    try {
      _profile = await repository.replaceRestrictions(nextList);
      return true;
    } on ApiException catch (e) {
      _actionError = e.message;
      return false;
    } catch (_) {
      _actionError = 'Kısıtlamalar kaydedilemedi.';
      return false;
    } finally {
      _isSaving = false;
      notifyListeners();
    }
  }

  @override
  void dispose() {
    authService.removeListener(_onAuthChanged);
    super.dispose();
  }
}
