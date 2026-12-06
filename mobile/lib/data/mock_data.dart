import '../models/analysis_result.dart';
import '../models/enums.dart';
import '../models/user_restriction.dart';

/// Aşama 1 için geçici sahte (mock) veriler.
///
/// Neden var?
/// Backend ve veritabanı henüz bağlanmadan önce tüm ekranları, durum
/// rozetlerini (çelişki, iz uyarısı, belirsiz, çelişki yok) ve navigasyonu
/// gerçekçi senaryolarla test edebilmek için.
///
/// Aşama 2–5 arasında bu dosya adım adım backend API çağrılarıyla değiştirilecek.
class MockData {
  MockData._();

  static const String _defaultDisclaimer =
      'Bu değerlendirme ürün etiketi verisine dayanır, tıbbi teşhis veya '
      'tedavi önerisi değildir. Tüketmeden önce ürün ambalajını her zaman '
      'kontrol edin.';

  /// Kısıtlama kataloğu (Türk Gıda Kodeksi 14 ana alerjen + yaygın kısıtlamalar).
  static const List<RestrictionOption> restrictionCatalog = [
    RestrictionOption(
      code: 'gluten',
      nameTr: 'Glüten (Buğday, Arpa, Çavdar)',
      defaultKind: RestrictionKind.medical,
      isMajorAllergen: true,
    ),
    RestrictionOption(
      code: 'milk',
      nameTr: 'Süt ve Süt Ürünleri',
      defaultKind: RestrictionKind.allergy,
      isMajorAllergen: true,
    ),
    RestrictionOption(
      code: 'lactose',
      nameTr: 'Laktoz',
      defaultKind: RestrictionKind.intolerance,
    ),
    RestrictionOption(
      code: 'nuts',
      nameTr: 'Sert Kabuklu Yemişler (Fındık, Badem, Ceviz)',
      defaultKind: RestrictionKind.allergy,
      isMajorAllergen: true,
    ),
    RestrictionOption(
      code: 'peanut',
      nameTr: 'Yer Fıstığı',
      defaultKind: RestrictionKind.allergy,
      isMajorAllergen: true,
    ),
    RestrictionOption(
      code: 'soy',
      nameTr: 'Soya',
      defaultKind: RestrictionKind.allergy,
      isMajorAllergen: true,
    ),
    RestrictionOption(
      code: 'egg',
      nameTr: 'Yumurta',
      defaultKind: RestrictionKind.allergy,
      isMajorAllergen: true,
    ),
    RestrictionOption(
      code: 'sesame',
      nameTr: 'Susam',
      defaultKind: RestrictionKind.allergy,
      isMajorAllergen: true,
    ),
    RestrictionOption(
      code: 'vegan',
      nameTr: 'Vegan Beslenme',
      defaultKind: RestrictionKind.preference,
    ),
    RestrictionOption(
      code: 'palm_oil',
      nameTr: 'Palm Yağı İçermesin',
      defaultKind: RestrictionKind.preference,
    ),
  ];

  /// Demo kullanıcısının başlangıç kısıtlamaları (4 ayrı türü gösterir).
  static List<UserRestriction> initialUserRestrictions() => [
    const UserRestriction(
      id: 'ur-1',
      restrictionCode: 'gluten',
      displayName: 'Glüten (Çölyak)',
      kind: RestrictionKind.medical,
      warnTraces: true,
    ),
    const UserRestriction(
      id: 'ur-2',
      restrictionCode: 'nuts',
      displayName: 'Sert Kabuklu Yemişler (Fındık vb.)',
      kind: RestrictionKind.allergy,
      warnTraces: true,
    ),
    const UserRestriction(
      id: 'ur-3',
      restrictionCode: 'lactose',
      displayName: 'Laktoz',
      kind: RestrictionKind.intolerance,
      warnTraces: false,
    ),
    const UserRestriction(
      id: 'ur-4',
      restrictionCode: 'palm_oil',
      displayName: 'Palm Yağı İçermesin',
      kind: RestrictionKind.preference,
      warnTraces: false,
    ),
  ];

  /// 4 farklı analiz durumunu da gösteren örnek ürün analizleri.
  static List<AnalysisResult> initialAnalyses() => [
    // 1) CONFLICT (çelişki + iz uyarısı)
    const AnalysisResult(
      id: 'sample-conflict',
      productName: 'Kakaolu Bisküvi',
      brand: 'Örnek Marka',
      barcode: '8690000000001',
      inputType: AnalysisInputType.barcode,
      overallStatus: AnalysisStatus.conflict,
      findings: [
        RestrictionFinding(
          restrictionNameTr: 'Glüten (Çölyak)',
          kind: RestrictionKind.medical,
          status: AnalysisStatus.conflict,
          evidence: [
            FindingEvidence(
              matchedText: 'Buğday unu',
              sourceLabelTr: 'Etiket metni',
              ruleLabelTr: 'Kesin içerir (sözlük eşleşmesi)',
            ),
            FindingEvidence(
              matchedText: 'en:gluten',
              sourceLabelTr: 'Open Food Facts beyanı',
              ruleLabelTr: 'Üretici/katkıcı alerjen etiketi',
            ),
          ],
        ),
        RestrictionFinding(
          restrictionNameTr: 'Sert Kabuklu Yemişler',
          kind: RestrictionKind.allergy,
          status: AnalysisStatus.traceWarning,
          evidence: [
            FindingEvidence(
              matchedText: 'Eser miktarda fındık içerebilir',
              sourceLabelTr: 'Etiket metni',
              ruleLabelTr: 'Çapraz bulaşma / iz beyanı',
            ),
          ],
        ),
      ],
      ingredients: [
        IngredientItem(
          rawText: 'Buğday unu',
          recognized: true,
          functionCategoryTr: 'Tahıl / Ana bileşen',
          explanationTr: 'Glüten içeren tahıl unu.',
        ),
        IngredientItem(
          rawText: 'Şeker',
          recognized: true,
          functionCategoryTr: 'Tatlandırıcı',
          explanationTr: 'Tat ve yapı kazandırır.',
        ),
        IngredientItem(
          rawText: 'Bitkisel yağ (palm)',
          recognized: true,
          functionCategoryTr: 'Yağ',
          explanationTr: 'Kıvam ve raf ömrü için kullanılan bitkisel yağ.',
        ),
        IngredientItem(
          rawText: 'Kakao (%4)',
          recognized: true,
          functionCategoryTr: 'Aroma / Renk bileşeni',
          explanationTr: 'Kakaolu tat ve renk verir.',
        ),
        IngredientItem(
          rawText: 'Emülgatör (soya lesitini, E322)',
          recognized: true,
          functionCategoryTr: 'Emülgatör',
          explanationTr: 'Yağ ve su bazlı bileşenlerin karışık kalmasını sağlar.',
        ),
        IngredientItem(
          rawText: 'Kabartıcı (sodyum bikarbonat, E500)',
          recognized: true,
          functionCategoryTr: 'Kabartıcı',
          explanationTr: 'Pişirme sırasında hamurun kabarmasını sağlar.',
        ),
      ],
      unknownIngredients: [],
      ingredientQuality: DataQualityLevel.sufficient,
      nutritionQuality: DataQualityLevel.partial,
      qualityIssues: ['Lif (fiber) besin değeri eksik.'],
      source: ProductSource(
        labelTr: 'Open Food Facts',
        isVerified: false,
        attribution: 'Veriler Open Food Facts katkıcılarına aittir (ODbL).',
        lastUpdatedTr: '14.03.2026',
      ),
      hasCrossContaminationInfo: true,
      traceNoticeTr: 'Etiket beyanı: Eser miktarda fındık ve süt içerebilir.',
      nutrition: NutritionInfo(
        basis: NutritionBasis.per100g,
        energyKcal: 480,
        fatG: 20.0,
        saturatedFatG: 9.5,
        carbohydratesG: 66.0,
        sugarsG: 30.0,
        proteinG: 6.0,
        saltG: 0.6,
      ),
      nutriScoreGrade: 'E',
      novaGroup: 4,
      createdAtTr: 'Bugün · 14:10',
      disclaimerTr: _defaultDisclaimer,
    ),

    // 2) TRACE_WARNING (doğrudan çelişki yok ama iz uyarısı var)
    const AnalysisResult(
      id: 'sample-trace',
      productName: 'Çilekli Kefir',
      brand: 'Örnek Süt Ürünleri',
      barcode: '8690000000002',
      inputType: AnalysisInputType.barcode,
      overallStatus: AnalysisStatus.traceWarning,
      findings: [
        RestrictionFinding(
          restrictionNameTr: 'Sert Kabuklu Yemişler',
          kind: RestrictionKind.allergy,
          status: AnalysisStatus.traceWarning,
          evidence: [
            FindingEvidence(
              matchedText: 'Fındık işleyen hatta üretilmiştir',
              sourceLabelTr: 'Etiket metni',
              ruleLabelTr: 'Çapraz bulaşma / iz beyanı',
            ),
          ],
        ),
      ],
      ingredients: [
        IngredientItem(
          rawText: 'Laktozsuz pastörize inek sütü',
          recognized: true,
          functionCategoryTr: 'Süt ürünü',
          explanationTr: 'Laktaz enzimi ile laktozu parçalanmış süt.',
        ),
        IngredientItem(
          rawText: 'Çilek püresi (%8)',
          recognized: true,
          functionCategoryTr: 'Meyve bileşeni',
          explanationTr: 'Doğal meyve aroması ve kıvam verir.',
        ),
        IngredientItem(
          rawText: 'Kefir mayası',
          recognized: true,
          functionCategoryTr: 'Fermentasyon kültürü',
          explanationTr: 'Sütün fermente olmasını sağlar.',
        ),
      ],
      unknownIngredients: [],
      ingredientQuality: DataQualityLevel.sufficient,
      nutritionQuality: DataQualityLevel.sufficient,
      qualityIssues: [],
      source: ProductSource(
        labelTr: 'Open Food Facts',
        isVerified: false,
        attribution: 'Veriler Open Food Facts katkıcılarına aittir (ODbL).',
        lastUpdatedTr: '20.09.2026',
      ),
      hasCrossContaminationInfo: true,
      traceNoticeTr: 'Etiket beyanı: Fındık işleyen hatta üretilmiştir.',
      nutrition: NutritionInfo(
        basis: NutritionBasis.per100ml,
        energyKcal: 62,
        fatG: 1.8,
        saturatedFatG: 1.1,
        carbohydratesG: 8.4,
        sugarsG: 7.5,
        fiberG: 0.3,
        proteinG: 3.1,
        saltG: 0.1,
      ),
      nutriScoreGrade: 'B',
      novaGroup: 3,
      createdAtTr: 'Bugün · 11:35',
      disclaimerTr: _defaultDisclaimer,
    ),

    // 3) UNCERTAIN (tanınmayan içerik + kaynağı belirsiz bileşen)
    const AnalysisResult(
      id: 'sample-uncertain',
      productName: 'Yulaflı Meyve Barı',
      brand: 'Kullanıcı Etiketi',
      inputType: AnalysisInputType.labelPhoto,
      overallStatus: AnalysisStatus.uncertain,
      findings: [
        RestrictionFinding(
          restrictionNameTr: 'Glüten (Çölyak)',
          kind: RestrictionKind.medical,
          status: AnalysisStatus.uncertain,
          evidence: [
            FindingEvidence(
              matchedText: 'Yulaf ezmesi',
              sourceLabelTr: 'Etiket fotoğrafı (onaylı metin)',
              ruleLabelTr:
                  'Kaynağa bağlı belirsizlik — "glütensiz yulaf" doğrulanmadı',
            ),
          ],
        ),
      ],
      ingredients: [
        IngredientItem(
          rawText: 'Hurma ezmesi',
          recognized: true,
          functionCategoryTr: 'Meyve / Bağlayıcı',
          explanationTr: 'Doğal tat ve kıvam verir.',
        ),
        IngredientItem(
          rawText: 'Yulaf ezmesi',
          recognized: true,
          functionCategoryTr: 'Tahıl',
          explanationTr:
              'Çölyak için yalnızca sertifikalı glütensiz yulaf uygundur; çapraz bulaşma riski taşır.',
        ),
        IngredientItem(
          rawText: 'Doğal aroma verici (kaynağı belirtilmemiş)',
          recognized: false,
          functionCategoryTr: 'Tanınmayan / Belirsiz',
          explanationTr:
              'Kaynak maddesi etikette açık değil; otomatik kesin değerlendirme yapılamaz.',
        ),
      ],
      unknownIngredients: ['Doğal aroma verici (kaynağı belirtilmemiş)'],
      ingredientQuality: DataQualityLevel.partial,
      nutritionQuality: DataQualityLevel.insufficient,
      qualityIssues: [
        '1 içerik kaynağı belirsiz olduğu için otomatik doğrulanamadı.',
        'Besin değerleri etiketten okunmadı.',
      ],
      source: ProductSource(
        labelTr: 'Etiket Fotoğrafı (Onaylı Metin)',
        isVerified: false,
      ),
      hasCrossContaminationInfo: false,
      nutrition: null,
      createdAtTr: 'Dün · 18:45',
      disclaimerTr: _defaultDisclaimer,
    ),

    // 4) NO_CONFLICT_FOUND (çelişki yok — ama "güvenli" denmiyor!)
    const AnalysisResult(
      id: 'sample-no-conflict',
      productName: 'Sade Pirinç Patlağı',
      brand: 'Örnek Tahıl',
      barcode: '8690000000004',
      inputType: AnalysisInputType.manual,
      overallStatus: AnalysisStatus.noConflictFound,
      findings: [],
      ingredients: [
        IngredientItem(
          rawText: 'Tam pirinç (%99)',
          recognized: true,
          functionCategoryTr: 'Tahıl / Ana bileşen',
          explanationTr: 'Doğal olarak glüten içermez.',
        ),
        IngredientItem(
          rawText: 'Deniz tuzu (%1)',
          recognized: true,
          functionCategoryTr: 'Tatlandırıcı / Koruyucu',
          explanationTr: 'Lezzet verir.',
        ),
      ],
      unknownIngredients: [],
      ingredientQuality: DataQualityLevel.sufficient,
      nutritionQuality: DataQualityLevel.sufficient,
      qualityIssues: [],
      source: ProductSource(
        labelTr: 'Manuel Giriş',
        isVerified: false,
      ),
      hasCrossContaminationInfo: false,
      nutrition: NutritionInfo(
        basis: NutritionBasis.per100g,
        energyKcal: 382,
        fatG: 2.8,
        saturatedFatG: 0.6,
        carbohydratesG: 79.5,
        sugarsG: 0.8,
        fiberG: 3.4,
        proteinG: 7.9,
        saltG: 1.0,
      ),
      nutriScoreGrade: 'A',
      novaGroup: 1,
      createdAtTr: 'Dün · 09:20',
      disclaimerTr: _defaultDisclaimer,
    ),
  ];
}
