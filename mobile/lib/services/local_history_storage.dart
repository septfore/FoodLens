import 'dart:convert';

import 'package:shared_preferences/shared_preferences.dart';

import '../models/analysis_result.dart';

/// Kullanıcının analiz geçmişinin cihaz içi depolama arayüzü.
///
/// Gizlilik öncelikli (Seçenek B) mimari gereği analiz geçmişi anlık görüntü
/// (snapshot) olarak yalnızca kullanıcının kendi cihazında saklanır; bulut
/// hesabında tutulmaz.
abstract class LocalHistoryStorage {
  Future<List<AnalysisResult>> loadAll();
  Future<void> saveAll(List<AnalysisResult> items);
  Future<void> clearAll();
}

/// Analiz geçmişini `SharedPreferences` içinde kalıcı JSON listesi olarak tutar.
class SharedPreferencesHistoryStorage implements LocalHistoryStorage {
  static const String storageKey = 'foodwise_local_history_v1';

  /// Cihaz depolamasını şişirmemek için tutulan en fazla geçmiş kaydı sayısı.
  static const int maxStoredItems = 100;

  @override
  Future<List<AnalysisResult>> loadAll() async {
    final prefs = await SharedPreferences.getInstance();
    final raw = prefs.getString(storageKey);
    if (raw == null || raw.trim().isEmpty) {
      return const <AnalysisResult>[];
    }

    try {
      final decoded = jsonDecode(raw);
      if (decoded is! List) {
        return const <AnalysisResult>[];
      }
      final results = <AnalysisResult>[];
      for (final entry in decoded) {
        if (entry is Map<String, dynamic>) {
          try {
            final parsed = AnalysisResult.fromJson(entry);
            if (parsed.id.isNotEmpty) {
              results.add(parsed);
            }
          } catch (_) {
            // Tekil bozuk kayıt tüm geçmişi bozmasın; atla.
          }
        }
      }
      return results;
    } on FormatException {
      return const <AnalysisResult>[];
    }
  }

  @override
  Future<void> saveAll(List<AnalysisResult> items) async {
    final prefs = await SharedPreferences.getInstance();
    final capped = items.take(maxStoredItems).toList();
    final encoded = jsonEncode([for (final item in capped) item.toJson()]);
    await prefs.setString(storageKey, encoded);
  }

  @override
  Future<void> clearAll() async {
    final prefs = await SharedPreferences.getInstance();
    await prefs.remove(storageKey);
  }
}

/// Birim ve widget testleri için bellek içi hızlı geçmiş deposu.
class InMemoryHistoryStorage implements LocalHistoryStorage {
  InMemoryHistoryStorage({
    List<AnalysisResult>? initial,
    this.shouldFailOnLoad = false,
  }) : _items = List<AnalysisResult>.from(initial ?? const <AnalysisResult>[]);

  List<AnalysisResult> _items;
  bool shouldFailOnLoad;

  @override
  Future<List<AnalysisResult>> loadAll() async {
    if (shouldFailOnLoad) {
      throw StateError('Yerel geçmiş deposu okunamadı.');
    }
    return List<AnalysisResult>.from(_items);
  }

  @override
  Future<void> saveAll(List<AnalysisResult> items) async {
    _items = items
        .take(SharedPreferencesHistoryStorage.maxStoredItems)
        .toList();
  }

  @override
  Future<void> clearAll() async {
    _items = <AnalysisResult>[];
  }
}
