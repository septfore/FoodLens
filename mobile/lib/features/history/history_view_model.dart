import 'package:flutter/foundation.dart';

import '../../data/mock_data.dart';
import '../../models/analysis_result.dart';

/// Geçmiş ekranının durumunu temsil eder (yükleniyor, hata, veri).
/// Boş durum, `status == HistoryViewState.loaded && items.isEmpty` ile anlaşılır.
enum HistoryViewState { loaded, loading, error }

/// Önceki ürün analizlerini yöneten ViewModel.
///
/// Aşama 1'de sahte verilerle çalışır; Aşama 8'de `GET /v1/analyses` uç noktasına
/// bağlanacak. Ayrıca arayüzdeki yükleniyor / hata / boş durum bileşenlerini
/// emülatörde elle test edebilmek için durum değiştirme metotları içerir.
class HistoryViewModel extends ChangeNotifier {
  HistoryViewModel() : _items = MockData.initialAnalyses();

  List<AnalysisResult> _items;
  HistoryViewState _state = HistoryViewState.loaded;
  String? _errorMessage;

  List<AnalysisResult> get items => List.unmodifiable(_items);
  HistoryViewState get state => _state;
  String? get errorMessage => _errorMessage;

  AnalysisResult? findById(String id) {
    for (final item in _items) {
      if (item.id == id) return item;
    }
    return null;
  }

  /// Yeni tamamlanan canlı analizi geçmiş listesinin en üstüne ekler.
  void addAnalysis(AnalysisResult result) {
    _items = [result, ..._items.where((item) => item.id != result.id)];
    _state = HistoryViewState.loaded;
    _errorMessage = null;
    notifyListeners();
  }

  void removeById(String id) {
    _items.removeWhere((item) => item.id == id);
    notifyListeners();
  }

  /// Test ve önizleme: yükleniyor durumunu gösterir.
  void showLoadingPreview() {
    _state = HistoryViewState.loading;
    _errorMessage = null;
    notifyListeners();
  }

  /// Test ve önizleme: ağ hatası durumunu gösterir.
  void showErrorPreview() {
    _state = HistoryViewState.error;
    _errorMessage =
        'Sunucuya ulaşılamadı. İnternet bağlantınızı kontrol edip tekrar deneyin.';
    notifyListeners();
  }

  /// Test ve önizleme: boş liste durumunu gösterir.
  void clearAll() {
    _items = [];
    _state = HistoryViewState.loaded;
    _errorMessage = null;
    notifyListeners();
  }

  /// Örnek analizleri geri yükler (hata sonrası "Tekrar Dene" için de kullanılır).
  void reloadMockData() {
    _items = MockData.initialAnalyses();
    _state = HistoryViewState.loaded;
    _errorMessage = null;
    notifyListeners();
  }
}
