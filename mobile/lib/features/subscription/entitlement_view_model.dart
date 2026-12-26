import 'package:flutter/foundation.dart';

import '../../config/env.dart';
import '../../core/api_exception.dart';
import '../../models/entitlement_status.dart';
import '../../repositories/entitlement_repository.dart';
import '../../services/auth_session_service.dart';
import '../../services/billing_service.dart';

/// Uygulama genelinde abonelik durumunu, haftalık akıllı işlem kotasını,
/// Apple ile Giriş oturumunu ve kalıcı hesap silme akışını yönetir.
class EntitlementViewModel extends ChangeNotifier {
  EntitlementViewModel({
    required this._repository,
    required this._authService,
    required this._billingService,
  }) : _status = EntitlementStatus.initialFree(
         privacyUrl: AppEnv.privacyPolicyUrl,
         termsUrl: AppEnv.termsOfUseUrl,
       );

  final EntitlementRepository _repository;
  final AuthSessionService _authService;
  final BillingService _billingService;

  EntitlementStatus _status;
  List<SubscriptionPlanOption> _plans = SubscriptionPlanOption.defaultPlans;
  bool _isLoading = false;
  bool _isBusy = false;
  String? _statusMessage;
  String? _errorMessage;

  EntitlementStatus get status => _status;
  WeeklyQuota get quota => _status.quota;
  List<SubscriptionPlanOption> get plans => _plans;
  bool get isPro => _status.isPro;
  bool get isSignedIn => _authService.isSignedIn || _status.isAuthenticated;
  AuthSession? get authSession => _authService.currentSession;
  bool get isLoading => _isLoading;
  bool get isBusy => _isBusy;
  String? get statusMessage => _statusMessage;
  String? get errorMessage => _errorMessage;
  bool get isAppleSignInSupported => _authService.isAppleSignInSupported;

  String get shortBadgeLabel {
    if (isPro) return 'Pro';
    if (!quota.enforcementEnabled || quota.isUnlimited) return 'Ücretsiz';
    return 'Ücretsiz · ${quota.remainingThisWeek}/${quota.weeklyLimit}';
  }

  Future<void> initialize() async {
    await _authService.ensureLoaded();
    if (_authService.currentSession?.userId != null) {
      await _billingService.logInUser(_authService.currentSession!.userId);
    }
    _plans = await _billingService.loadOfferings();
    await refresh(silent: true);
  }

  Future<void> refresh({bool silent = false}) async {
    if (!silent) {
      _isLoading = true;
      _errorMessage = null;
      notifyListeners();
    }
    try {
      await _authService.ensureLoaded();
      _status = await _repository.getEntitlement();
      _errorMessage = null;
    } on ApiException catch (e) {
      if (e.statusCode == 401 && _authService.isSignedIn) {
        // Süresi dolmuş / silinmiş oturumu temizle ve misafir olarak tekrar oku
        await _authService.signOut();
        try {
          _status = await _repository.getEntitlement();
        } catch (_) {}
      }
      if (!silent) {
        _errorMessage = e.message;
      }
    } catch (_) {
      if (!silent) {
        _errorMessage = 'Abonelik ve kota bilgisi şu an güncellenemedi.';
      }
    } finally {
      _isLoading = false;
      notifyListeners();
    }
  }

  Future<bool> signInWithApple() async {
    _isBusy = true;
    _errorMessage = null;
    _statusMessage = null;
    notifyListeners();

    try {
      final session = await _authService.signInWithApple();
      await _billingService.logInUser(session.userId);
      await refresh(silent: true);
      _statusMessage =
          'Apple hesabınızla giriş yapıldı. Kişisel alerji ve sağlık '
          'verileriniz cihazınızda kalmaya devam eder.';
      return true;
    } on AuthFlowException catch (e) {
      _errorMessage = e.message;
      return false;
    } catch (_) {
      _errorMessage = 'Apple ile Giriş sırasında beklenmeyen bir hata oluştu.';
      return false;
    } finally {
      _isBusy = false;
      notifyListeners();
    }
  }

  Future<void> signOut() async {
    _isBusy = true;
    _errorMessage = null;
    _statusMessage = null;
    notifyListeners();
    try {
      await _billingService.logOutUser();
      await _authService.signOut();
      await refresh(silent: true);
      _statusMessage = 'Oturum kapatıldı. Yerel beslenme profiliniz korundu.';
    } finally {
      _isBusy = false;
      notifyListeners();
    }
  }

  Future<bool> purchasePlan(SubscriptionPlanOption plan) async {
    _isBusy = true;
    _errorMessage = null;
    _statusMessage = null;
    notifyListeners();

    try {
      // Aboneliğin cihazlar arasında korunması için önce Apple ile Giriş gerekir
      if (!isSignedIn) {
        final signedIn = await signInWithApple();
        if (!signedIn) {
          return false;
        }
      }

      _isBusy = true;
      notifyListeners();

      final outcome = await _billingService.purchase(plan);
      if (!outcome.success) {
        if (!outcome.cancelled) {
          _errorMessage = outcome.messageTr;
        } else {
          _statusMessage = outcome.messageTr;
        }
        return false;
      }

      // Satın alma sonrası backend / RevenueCat senkronizasyonu
      try {
        final synced = await _repository.restorePurchases();
        _status = synced.entitlement;
        _statusMessage = synced.messageTr;
      } catch (_) {
        await refresh(silent: true);
        _statusMessage = outcome.messageTr;
      }
      return _status.isPro;
    } on ApiException catch (e) {
      _errorMessage = e.message;
      return false;
    } finally {
      _isBusy = false;
      notifyListeners();
    }
  }

  /// Apple App Store Review zorunluluğu: Satın Alımları Geri Yükle.
  Future<bool> restorePurchases() async {
    _isBusy = true;
    _errorMessage = null;
    _statusMessage = null;
    notifyListeners();

    try {
      if (!isSignedIn) {
        _errorMessage =
            'Satın alımlarınızı geri yüklemek için önce Apple hesabınızla '
            'giriş yapmanız gerekiyor.';
        return false;
      }

      final storeResult = await _billingService.restoreStorePurchases();
      if (!storeResult.success) {
        _errorMessage = storeResult.messageTr;
        return false;
      }

      final serverResult = await _repository.restorePurchases();
      _status = serverResult.entitlement;
      _statusMessage = serverResult.messageTr;
      return serverResult.restored;
    } on ApiException catch (e) {
      _errorMessage = e.message;
      return false;
    } catch (_) {
      _errorMessage = 'Satın alımlar geri yüklenirken beklenmeyen bir hata oluştu.';
      return false;
    } finally {
      _isBusy = false;
      notifyListeners();
    }
  }

  /// Apple Guideline 5.1.1(v) zorunluluğu: Hesabı ve tüm sunucu kayıtlarını kalıcı sil.
  Future<bool> deleteAccount() async {
    _isBusy = true;
    _errorMessage = null;
    _statusMessage = null;
    notifyListeners();

    try {
      final result = await _repository.deleteAccount();
      await _billingService.logOutUser();
      await _authService.clearAfterAccountDeletion();
      _status = EntitlementStatus.initialFree(
        privacyUrl: _status.privacyUrl,
        termsUrl: _status.termsUrl,
      );
      _statusMessage = result.messageTr;
      return result.deleted;
    } on ApiException catch (e) {
      _errorMessage = e.message;
      return false;
    } catch (_) {
      _errorMessage = 'Hesap silme işlemi tamamlanamadı. Lütfen tekrar deneyin.';
      return false;
    } finally {
      _isBusy = false;
      notifyListeners();
    }
  }

  void clearBanners() {
    if (_statusMessage == null && _errorMessage == null) return;
    _statusMessage = null;
    _errorMessage = null;
    notifyListeners();
  }
}
