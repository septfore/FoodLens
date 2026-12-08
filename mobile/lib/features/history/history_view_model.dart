import 'package:flutter/foundation.dart';

import '../../data/mock_data.dart';
import '../../models/analysis_result.dart';
import '../../models/enums.dart';
import '../../services/local_history_storage.dart';

/// Geçmiş ekranının durumunu temsil eder (yükleniyor, hata, veri).
/// Boş durum, `state == HistoryViewState.loaded && items.isEmpty` ile anlaşılır.
enum HistoryViewState { loaded, loading, error }

/// Silinen bir geçmiş kaydını "Geri Al" aksiyonuyla aynı sırasına döndürmek
/// için tutulan geçici kayıt.
class RemovedHistoryEntry {
  const RemovedHistoryEntry({
    required this.item,
    required this.index,
  });

  final AnalysisResult item;
  final int index;
}

/// Kullanıcının cihazda kalıcı olarak saklanan analiz geçmişini yönetir.
///
/// Aşama 8 özellikleri:
/// - `LocalHistoryStorage` (`SharedPreferences`) üzerinden kalıcı saklama
/// - Türkçe aksan/harf toleranslı arama + durum filtresi
/// - İstemci tarafı sayfalama (`pageSize`, `loadMore`, `hasMore`)
/// - Tekil silme + geri alma (`restoreEntry`) ve toplu temizleme (`clearAll`)
class HistoryViewModel extends ChangeNotifier {
  HistoryViewModel({
    required this.storage,
    this.pageSize = defaultPageSize,
  }) : assert(pageSize > 0),
       _visibleLimit = pageSize {
    loadHistory();
  }

  static const int defaultPageSize = 10;

  final LocalHistoryStorage storage;
  final int pageSize;

  List<AnalysisResult> _items = const <AnalysisResult>[];
  HistoryViewState _state = HistoryViewState.loading;
  String? _errorMessage;
  String _searchQuery = '';
  AnalysisStatus? _statusFilter;
  int _visibleLimit;

  List<AnalysisResult> get items => List.unmodifiable(_items);
  HistoryViewState get state => _state;
  String? get errorMessage => _errorMessage;
  String get searchQuery => _searchQuery;
  AnalysisStatus? get statusFilter => _statusFilter;
  bool get hasActiveFilters =>
      _searchQuery.trim().isNotEmpty || _statusFilter != null;

  /// Arama ve durum filtresine uyan tüm geçmiş kayıtları.
  List<AnalysisResult> get filteredItems {
    final normQuery = _foldTurkishLower(_searchQuery.trim());
    return _items.where((item) {
      if (_statusFilter != null && item.overallStatus != _statusFilter) {
        return false;
      }
      if (normQuery.isEmpty) {
        return true;
      }
      final haystack = _foldTurkishLower(
        '${item.productName} ${item.brand ?? ''} ${item.barcode ?? ''}',
      );
      return haystack.contains(normQuery);
    }).toList();
  }

  /// Sayfalama sınırına göre ekranda şu an gösterilen kayıtlar.
  List<AnalysisResult> get visibleItems {
    final filtered = filteredItems;
    if (filtered.length <= _visibleLimit) {
      return List.unmodifiable(filtered);
    }
    return List.unmodifiable(filtered.sublist(0, _visibleLimit));
  }

  bool get hasMore => filteredItems.length > _visibleLimit;

  int get remainingCount {
    final diff = filteredItems.length - _visibleLimit;
    return diff > 0 ? diff : 0;
  }

  AnalysisResult? findById(String id) {
    for (final item in _items) {
      if (item.id == id) return item;
    }
    return null;
  }

  /// Yerel cihaz deposundan tüm kayıtlı analizleri yükler.
  Future<void> loadHistory() async {
    _state = HistoryViewState.loading;
    _errorMessage = null;
    notifyListeners();

    try {
      final loaded = await storage.loadAll();
      _items = _sortNewestFirst(loaded);
      _visibleLimit = pageSize;
      _state = HistoryViewState.loaded;
      _errorMessage = null;
    } catch (_) {
      _state = HistoryViewState.error;
      _errorMessage =
          'Kayıtlı analiz geçmişi okunamadı. Lütfen tekrar deneyin.';
    }
    notifyListeners();
  }

  /// Yeni tamamlanan analizi geçmişin en üstüne ekler ve cihaza kaydeder.
  Future<void> addAnalysis(AnalysisResult result) async {
    final next = <AnalysisResult>[
      result,
      ..._items.where((item) => item.id != result.id),
    ].take(SharedPreferencesHistoryStorage.maxStoredItems).toList();

    _items = next;
    _state = HistoryViewState.loaded;
    _errorMessage = null;
    notifyListeners();

    await _persistSafely();
  }

  /// Geçmişteki bir analizin ürün başlığını günceller ve cihaza kaydeder.
  Future<void> renameById(String id, String newName) async {
    final cleaned = newName.trim();
    if (cleaned.isEmpty) return;

    final index = _items.indexWhere((item) => item.id == id);
    if (index == -1) return;

    _items = [
      for (var i = 0; i < _items.length; i++)
        if (i == index) _items[i].copyWith(productName: cleaned) else _items[i],
    ];
    notifyListeners();

    await _persistSafely();
  }

  /// Tek bir analizi geçmişten siler ve "Geri Al" için kaydını döner.
  Future<RemovedHistoryEntry?> removeById(String id) async {
    final index = _items.indexWhere((item) => item.id == id);
    if (index == -1) return null;

    final removed = RemovedHistoryEntry(item: _items[index], index: index);
    _items = [
      for (var i = 0; i < _items.length; i++)
        if (i != index) _items[i],
    ];
    notifyListeners();

    await _persistSafely();
    return removed;
  }

  /// Az önce silinen kaydı aynı konumuna geri yükler ("Geri Al").
  Future<void> restoreEntry(RemovedHistoryEntry entry) async {
    final withoutDup = _items.where((item) => item.id != entry.item.id).toList();
    final safeIndex = entry.index.clamp(0, withoutDup.length);
    withoutDup.insert(safeIndex, entry.item);
    _items = withoutDup
        .take(SharedPreferencesHistoryStorage.maxStoredItems)
        .toList();
    _state = HistoryViewState.loaded;
    _errorMessage = null;
    notifyListeners();

    await _persistSafely();
  }

  /// Tüm yerel analiz geçmişini kalıcı olarak siler.
  Future<void> clearAll() async {
    _items = const <AnalysisResult>[];
    _searchQuery = '';
    _statusFilter = null;
    _visibleLimit = pageSize;
    _state = HistoryViewState.loaded;
    _errorMessage = null;
    notifyListeners();

    try {
      await storage.clearAll();
    } catch (_) {
      // Yerel temizlikte hata olursa bellek içi boş durum korunur.
    }
  }

  /// Demo veya test amacıyla 4 örnek analizi mevcut geçmişe ekler.
  Future<void> loadDemoSamples() async {
    final samples = MockData.initialAnalyses();
    final sampleIds = {for (final s in samples) s.id};
    _items = [
      ..._items.where((item) => !sampleIds.contains(item.id)),
      ...samples,
    ].take(SharedPreferencesHistoryStorage.maxStoredItems).toList();
    _visibleLimit = pageSize;
    _state = HistoryViewState.loaded;
    _errorMessage = null;
    notifyListeners();

    await _persistSafely();
  }

  void setSearchQuery(String query) {
    if (_searchQuery == query) return;
    _searchQuery = query;
    _visibleLimit = pageSize;
    notifyListeners();
  }

  void setStatusFilter(AnalysisStatus? status) {
    if (_statusFilter == status) return;
    _statusFilter = status;
    _visibleLimit = pageSize;
    notifyListeners();
  }

  void clearFilters() {
    if (!hasActiveFilters) return;
    _searchQuery = '';
    _statusFilter = null;
    _visibleLimit = pageSize;
    notifyListeners();
  }

  /// Bir sonraki geçmiş sayfasını (`pageSize` adet daha) açar.
  void loadMore() {
    if (!hasMore) return;
    _visibleLimit += pageSize;
    notifyListeners();
  }

  Future<void> _persistSafely() async {
    try {
      await storage.saveAll(_items);
    } catch (_) {
      // Depolama yazma hatası aktif ekran akışını çökertmez.
    }
  }

  List<AnalysisResult> _sortNewestFirst(List<AnalysisResult> list) {
    final copy = List<AnalysisResult>.from(list);
    copy.sort((a, b) {
      final da = a.createdAtIso != null ? DateTime.tryParse(a.createdAtIso!) : null;
      final db = b.createdAtIso != null ? DateTime.tryParse(b.createdAtIso!) : null;
      if (da != null && db != null) {
        return db.compareTo(da);
      }
      if (da != null) return -1;
      if (db != null) return 1;
      return 0;
    });
    return copy;
  }

  static String _foldTurkishLower(String input) {
    final buffer = StringBuffer();
    for (var i = 0; i < input.length; i++) {
      final ch = input[i];
      if (ch == '\u0307') continue;
      final mapped = switch (ch) {
        'İ' || 'I' || 'ı' => 'i',
        'Ğ' || 'ğ' => 'g',
        'Ş' || 'ş' => 's',
        'Ç' || 'ç' => 'c',
        'Ö' || 'ö' => 'o',
        'Ü' || 'ü' => 'u',
        _ => ch.toLowerCase(),
      };
      buffer.write(mapped);
    }
    return buffer.toString();
  }
}
