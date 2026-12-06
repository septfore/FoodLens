import 'package:flutter/foundation.dart';

import '../../core/api_exception.dart';
import '../../models/health_status.dart';
import '../../repositories/health_repository.dart';

/// Backend bağlantı göstergesinin olası durumları.
enum BackendConnectionState { checking, connected, error }

/// Ana ekrandaki backend bağlantı durumunu yöneten ViewModel.
class BackendStatusViewModel extends ChangeNotifier {
  BackendStatusViewModel(
    this._repository, {
    bool checkImmediately = true,
  }) {
    if (checkImmediately) {
      checkConnection();
    }
  }

  final HealthRepository _repository;

  BackendConnectionState _state = BackendConnectionState.checking;
  HealthStatus? _health;
  String? _errorMessage;

  BackendConnectionState get state => _state;
  HealthStatus? get health => _health;
  String? get errorMessage => _errorMessage;
  String get baseUrl => _repository.baseUrl;

  Future<void> checkConnection() async {
    _state = BackendConnectionState.checking;
    _errorMessage = null;
    notifyListeners();

    try {
      final result = await _repository.checkHealth();
      if (result.isOk) {
        _health = result;
        _state = BackendConnectionState.connected;
      } else {
        _health = null;
        _state = BackendConnectionState.error;
        _errorMessage = 'Backend beklenmeyen durum döndürdü: ${result.status}';
      }
    } on ApiException catch (e) {
      _health = null;
      _state = BackendConnectionState.error;
      _errorMessage = e.message;
    } catch (_) {
      _health = null;
      _state = BackendConnectionState.error;
      _errorMessage = 'Backend bağlantısı kontrol edilirken beklenmeyen hata oluştu.';
    }

    notifyListeners();
  }
}
