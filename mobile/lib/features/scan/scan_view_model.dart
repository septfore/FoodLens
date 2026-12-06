import 'package:flutter/foundation.dart';

import '../../core/api_exception.dart';
import '../../models/product.dart';
import '../../repositories/product_repository.dart';

/// Barkod sorgulama ekranının olası durumları.
enum ScanLookupState { idle, loading, notFound, error }

/// Barkod doğrulama ve backend ürün sorgusunu yöneten ViewModel.
class ScanViewModel extends ChangeNotifier {
  ScanViewModel(this._repository);

  final ProductRepository _repository;

  ScanLookupState _state = ScanLookupState.idle;
  String? _message;
  String? _lastBarcode;
  bool _suggestLabelScan = false;

  ScanLookupState get state => _state;
  String? get message => _message;
  String? get lastBarcode => _lastBarcode;
  bool get suggestLabelScan => _suggestLabelScan;

  /// Barkodu yerel olarak doğrular ve backend'den ürünü sorgular.
  /// Ürün bulunursa `Product` döner; bulunamazsa veya hata oluşursa `null` döner
  /// ve arayüzün göstereceği durumu günceller.
  Future<Product?> lookupBarcode(String rawBarcode) async {
    final cleaned = rawBarcode.replaceAll(RegExp(r'[\s\-]'), '');
    if (!RegExp(r'^\d{8,14}$').hasMatch(cleaned)) {
      _state = ScanLookupState.error;
      _message = 'Lütfen 8 ile 14 hane arasında yalnızca rakam içeren bir barkod girin.';
      _lastBarcode = cleaned;
      _suggestLabelScan = false;
      notifyListeners();
      return null;
    }

    _state = ScanLookupState.loading;
    _message = null;
    _lastBarcode = cleaned;
    _suggestLabelScan = false;
    notifyListeners();

    try {
      final product = await _repository.fetchByBarcode(cleaned);
      _state = ScanLookupState.idle;
      notifyListeners();
      return product;
    } on ApiException catch (e) {
      if (e.code == 'PRODUCT_NOT_FOUND' || e.type == ApiErrorType.notFound) {
        _state = ScanLookupState.notFound;
        _message = e.message;
        _suggestLabelScan = true;
      } else {
        _state = ScanLookupState.error;
        _message = e.message;
        _suggestLabelScan = e.suggestedAction == 'SCAN_LABEL';
      }
      notifyListeners();
      return null;
    } catch (_) {
      _state = ScanLookupState.error;
      _message = 'Ürün sorgulanırken beklenmeyen bir hata oluştu.';
      _suggestLabelScan = true;
      notifyListeners();
      return null;
    }
  }

  void reset() {
    _state = ScanLookupState.idle;
    _message = null;
    _suggestLabelScan = false;
    notifyListeners();
  }
}
