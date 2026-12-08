import 'package:flutter_test/flutter_test.dart';

import 'package:foodwise/features/history/history_view_model.dart';
import 'package:foodwise/models/analysis_result.dart';
import 'package:foodwise/models/enums.dart';
import 'package:foodwise/services/local_history_storage.dart';

AnalysisResult _makeAnalysis({
  required String id,
  required String name,
  String? brand,
  String? barcode,
  AnalysisStatus status = AnalysisStatus.noConflictFound,
  AnalysisInputType inputType = AnalysisInputType.manual,
  String? createdAtIso,
}) {
  return AnalysisResult(
    id: id,
    productName: name,
    brand: brand,
    barcode: barcode,
    inputType: inputType,
    overallStatus: status,
    findings: status == AnalysisStatus.conflict
        ? const [
            RestrictionFinding(
              restrictionNameTr: 'Glüten (Çölyak)',
              kind: RestrictionKind.medical,
              status: AnalysisStatus.conflict,
              evidence: [
                FindingEvidence(
                  matchedText: 'Buğday unu',
                  sourceLabelTr: 'Etiket metni',
                  ruleLabelTr: 'Kesin içerir',
                  matchMethod: 'alias',
                ),
              ],
            ),
          ]
        : const <RestrictionFinding>[],
    ingredients: const [
      IngredientItem(
        rawText: 'Pirinç unu',
        recognized: true,
        functionCategoryTr: 'Tahıl',
        explanationTr: 'Doğal olarak glüten içermez.',
        matchMethod: 'alias',
      ),
    ],
    unknownIngredients: const <String>[],
    ingredientQuality: DataQualityLevel.sufficient,
    nutritionQuality: DataQualityLevel.partial,
    qualityIssues: const ['Lif eksik.'],
    source: const ProductSource(
      labelTr: 'Etiket Fotoğrafı (Onaylı Metin)',
      isVerified: false,
      attribution: 'Kullanıcı etiketine dayanır.',
      lastUpdatedTr: '08.12.2026',
    ),
    hasCrossContaminationInfo: false,
    nutrition: const NutritionInfo(
      basis: NutritionBasis.per100g,
      energyKcal: 350,
      fatG: 5.2,
      sugarsG: 12.0,
      proteinG: 7.5,
      saltG: 0.4,
    ),
    nutriScoreGrade: 'B',
    novaGroup: 2,
    createdAtTr: 'Bugün · 12:00',
    createdAtIso: createdAtIso ?? '2026-12-08T09:00:00Z',
    disclaimerTr: 'Tıbbi tavsiye değildir.',
    rulesVersion: '2026.12.2',
    aiInfo: const AiAnalysisInfo(
      status: 'used',
      reason: 'gemini_structured_parse',
      model: 'gemini-3.5-flash-lite',
      cached: false,
    ),
  );
}

void main() {
  group('Aşama 8 Analiz Geçmişi model ve ViewModel birim testleri', () {
    test('AnalysisResult.toJson / fromJson tüm alanları kayıpsız korur', () {
      final original = _makeAnalysis(
        id: 'snap-1',
        name: 'Kakaolu Bisküvi',
        brand: 'Örnek',
        barcode: '8690000000001',
        status: AnalysisStatus.conflict,
        inputType: AnalysisInputType.barcode,
      );

      final roundTrip = AnalysisResult.fromJson(original.toJson());

      expect(roundTrip.id, original.id);
      expect(roundTrip.productName, original.productName);
      expect(roundTrip.brand, original.brand);
      expect(roundTrip.barcode, original.barcode);
      expect(roundTrip.inputType, AnalysisInputType.barcode);
      expect(roundTrip.overallStatus, AnalysisStatus.conflict);
      expect(roundTrip.findings.length, 1);
      expect(roundTrip.findings.first.evidence.first.matchMethod, 'alias');
      expect(roundTrip.ingredients.length, 1);
      expect(roundTrip.nutrition?.energyKcal, 350);
      expect(roundTrip.nutriScoreGrade, 'B');
      expect(roundTrip.novaGroup, 2);
      expect(roundTrip.rulesVersion, '2026.12.2');
      expect(roundTrip.aiInfo?.model, 'gemini-3.5-flash-lite');
      expect(roundTrip.createdAtIso, '2026-12-08T09:00:00Z');
    });

    test('Geçmiş kalıcı olarak kaydedilir ve yeni oturumda geri yüklenir', () async {
      final storage = InMemoryHistoryStorage();
      final vm1 = HistoryViewModel(storage: storage);
      await Future<void>.delayed(Duration.zero);

      expect(vm1.state, HistoryViewState.loaded);
      expect(vm1.items, isEmpty);

      await vm1.addAnalysis(
        _makeAnalysis(
          id: 'a-1',
          name: 'Pirinç Patlağı',
          createdAtIso: '2026-12-08T08:00:00Z',
        ),
      );
      await vm1.addAnalysis(
        _makeAnalysis(
          id: 'a-2',
          name: 'Çilekli Kefir',
          status: AnalysisStatus.traceWarning,
          createdAtIso: '2026-12-08T09:30:00Z',
        ),
      );

      // Uygulama yeniden açılmış gibi aynı depodan yeni ViewModel oluştur
      final vm2 = HistoryViewModel(storage: storage);
      await Future<void>.delayed(Duration.zero);

      expect(vm2.items.length, 2);
      expect(vm2.items.first.id, 'a-2');
      expect(vm2.items.last.id, 'a-1');
    });

    test('Sayfalama (pageSize) ve Daha Fazla Göster doğru çalışır', () async {
      final initial = [
        for (var i = 1; i <= 7; i++)
          _makeAnalysis(
            id: 'item-$i',
            name: 'Ürün $i',
            createdAtIso: '2026-12-08T0$i:00:00Z',
          ),
      ];
      final vm = HistoryViewModel(
        storage: InMemoryHistoryStorage(initial: initial),
        pageSize: 3,
      );
      await Future<void>.delayed(Duration.zero);

      expect(vm.items.length, 7);
      expect(vm.visibleItems.length, 3);
      expect(vm.hasMore, isTrue);
      expect(vm.remainingCount, 4);

      vm.loadMore();
      expect(vm.visibleItems.length, 6);
      expect(vm.hasMore, isTrue);
      expect(vm.remainingCount, 1);

      vm.loadMore();
      expect(vm.visibleItems.length, 7);
      expect(vm.hasMore, isFalse);
      expect(vm.remainingCount, 0);
    });

    test('Türkçe arama ve durum filtresi kayıtları daraltır ve sayfalamayı sıfırlar', () async {
      final storage = InMemoryHistoryStorage(
        initial: [
          _makeAnalysis(
            id: '1',
            name: 'Çilekli Kefir',
            brand: 'Sütçü',
            status: AnalysisStatus.traceWarning,
          ),
          _makeAnalysis(
            id: '2',
            name: 'Kakaolu Bisküvi',
            barcode: '8690001234567',
            status: AnalysisStatus.conflict,
          ),
          _makeAnalysis(
            id: '3',
            name: 'Sade Pirinç Patlağı',
            status: AnalysisStatus.noConflictFound,
          ),
        ],
      );
      final vm = HistoryViewModel(storage: storage, pageSize: 2);
      await Future<void>.delayed(Duration.zero);

      vm.setSearchQuery('cilek');
      expect(vm.filteredItems.length, 1);
      expect(vm.filteredItems.single.id, '1');

      vm.setSearchQuery('8690001234567');
      expect(vm.filteredItems.length, 1);
      expect(vm.filteredItems.single.id, '2');

      vm.clearFilters();
      expect(vm.filteredItems.length, 3);

      vm.setStatusFilter(AnalysisStatus.conflict);
      expect(vm.filteredItems.length, 1);
      expect(vm.filteredItems.single.id, '2');
    });

    test('Tekil silme, Geri Al (restoreEntry) ve clearAll depoya yansır', () async {
      final storage = InMemoryHistoryStorage(
        initial: [
          _makeAnalysis(id: '1', name: 'Ürün A', createdAtIso: '2026-12-08T09:00:00Z'),
          _makeAnalysis(id: '2', name: 'Ürün B', createdAtIso: '2026-12-08T08:00:00Z'),
        ],
      );
      final vm = HistoryViewModel(storage: storage);
      await Future<void>.delayed(Duration.zero);

      final removed = await vm.removeById('1');
      expect(removed, isNotNull);
      expect(vm.items.length, 1);
      expect((await storage.loadAll()).length, 1);

      await vm.restoreEntry(removed!);
      expect(vm.items.length, 2);
      expect(vm.items.first.id, '1');

      await vm.renameById('1', 'Fındıklı Gofret');
      expect(vm.items.first.productName, 'Fındıklı Gofret');
      expect((await storage.loadAll()).first.productName, 'Fındıklı Gofret');

      await vm.clearAll();
      expect(vm.items, isEmpty);
      expect(await storage.loadAll(), isEmpty);
    });

    test('Depo okuma hatasında error durumuna geçer ve yeniden deneme ile düzelir', () async {
      final storage = InMemoryHistoryStorage(shouldFailOnLoad: true);
      final vm = HistoryViewModel(storage: storage);
      await Future<void>.delayed(Duration.zero);

      expect(vm.state, HistoryViewState.error);
      expect(vm.errorMessage, isNotNull);

      storage.shouldFailOnLoad = false;
      await vm.loadHistory();
      expect(vm.state, HistoryViewState.loaded);
      expect(vm.items, isEmpty);
    });
  });
}
