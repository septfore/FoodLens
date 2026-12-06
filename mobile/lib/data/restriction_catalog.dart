import '../models/enums.dart';
import '../models/user_restriction.dart';

/// Türk Gıda Kodeksi 14 ana alerjen + deterministik kontrol edilebilen
/// hastalık/intolerans ve beslenme tercihlerinin çevrimdışı kataloğu.
///
/// Backend'deki `public.restrictions` tablosuyla birebir aynı kodları kullanır.
class RestrictionCatalog {
  RestrictionCatalog._();

  /// Adım 1 (Alerjenler) ekranında sunulan ana alerjen listesi.
  static const List<RestrictionOption> allergens = [
    RestrictionOption(
      code: 'milk',
      nameTr: 'Süt ve Süt Ürünleri',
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
      code: 'sesame',
      nameTr: 'Susam',
      defaultKind: RestrictionKind.allergy,
      isMajorAllergen: true,
    ),
    RestrictionOption(
      code: 'gluten',
      nameTr: 'Buğday / Glüten',
      defaultKind: RestrictionKind.allergy,
      isMajorAllergen: true,
    ),
    RestrictionOption(
      code: 'fish',
      nameTr: 'Balık',
      defaultKind: RestrictionKind.allergy,
      isMajorAllergen: true,
    ),
    RestrictionOption(
      code: 'crustaceans',
      nameTr: 'Kabuklular (Karides, Yengeç)',
      defaultKind: RestrictionKind.allergy,
      isMajorAllergen: true,
    ),
    RestrictionOption(
      code: 'molluscs',
      nameTr: 'Yumuşakçalar (Midye, Kalamar)',
      defaultKind: RestrictionKind.allergy,
      isMajorAllergen: true,
    ),
    RestrictionOption(
      code: 'celery',
      nameTr: 'Kereviz',
      defaultKind: RestrictionKind.allergy,
      isMajorAllergen: true,
    ),
    RestrictionOption(
      code: 'mustard',
      nameTr: 'Hardal',
      defaultKind: RestrictionKind.allergy,
      isMajorAllergen: true,
    ),
    RestrictionOption(
      code: 'lupin',
      nameTr: 'Acı Bakla (Lupin)',
      defaultKind: RestrictionKind.allergy,
      isMajorAllergen: true,
    ),
    RestrictionOption(
      code: 'sulphites',
      nameTr: 'Kükürt Dioksit ve Sülfitler',
      defaultKind: RestrictionKind.allergy,
      isMajorAllergen: true,
    ),
  ];

  /// Adım 2 (Hastalık kaynaklı ve intolerans) — yalnızca etiket metniyle
  /// deterministik doğrulanabilen durumlar.
  static const RestrictionOption celiacGluten = RestrictionOption(
    code: 'gluten',
    nameTr: 'Çölyak (Glüten Kısıtlaması)',
    defaultKind: RestrictionKind.medical,
    isMajorAllergen: true,
  );

  static const RestrictionOption lactoseIntolerance = RestrictionOption(
    code: 'lactose',
    nameTr: 'Laktoz İntoleransı',
    defaultKind: RestrictionKind.intolerance,
  );

  /// İsteğe bağlı beslenme tercihleri.
  static const List<RestrictionOption> preferences = [
    RestrictionOption(
      code: 'vegan',
      nameTr: 'Vegan Beslenme',
      defaultKind: RestrictionKind.preference,
    ),
    RestrictionOption(
      code: 'vegetarian',
      nameTr: 'Vejetaryen Beslenme',
      defaultKind: RestrictionKind.preference,
    ),
    RestrictionOption(
      code: 'palm_oil',
      nameTr: 'Palm Yağı İçermesin',
      defaultKind: RestrictionKind.preference,
    ),
  ];

  /// Profil ekranındaki "Katalogdan Ekle" için tüm tekil standart kısıtlamalar.
  static const List<RestrictionOption> all = [
    celiacGluten,
    lactoseIntolerance,
    RestrictionOption(
      code: 'milk',
      nameTr: 'Süt ve Süt Ürünleri',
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
      code: 'sesame',
      nameTr: 'Susam',
      defaultKind: RestrictionKind.allergy,
      isMajorAllergen: true,
    ),
    RestrictionOption(
      code: 'fish',
      nameTr: 'Balık',
      defaultKind: RestrictionKind.allergy,
      isMajorAllergen: true,
    ),
    RestrictionOption(
      code: 'crustaceans',
      nameTr: 'Kabuklular (Karides, Yengeç)',
      defaultKind: RestrictionKind.allergy,
      isMajorAllergen: true,
    ),
    RestrictionOption(
      code: 'molluscs',
      nameTr: 'Yumuşakçalar (Midye, Kalamar)',
      defaultKind: RestrictionKind.allergy,
      isMajorAllergen: true,
    ),
    RestrictionOption(
      code: 'celery',
      nameTr: 'Kereviz',
      defaultKind: RestrictionKind.allergy,
      isMajorAllergen: true,
    ),
    RestrictionOption(
      code: 'mustard',
      nameTr: 'Hardal',
      defaultKind: RestrictionKind.allergy,
      isMajorAllergen: true,
    ),
    RestrictionOption(
      code: 'lupin',
      nameTr: 'Acı Bakla (Lupin)',
      defaultKind: RestrictionKind.allergy,
      isMajorAllergen: true,
    ),
    RestrictionOption(
      code: 'sulphites',
      nameTr: 'Kükürt Dioksit ve Sülfitler',
      defaultKind: RestrictionKind.allergy,
      isMajorAllergen: true,
    ),
    ...preferences,
  ];
}
