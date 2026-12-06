/// Uygulama genelinde kullanılan sabit durum ve tür tanımları.
///
/// Metin yerine enum kullanmak yazım hatalarını derleme anında yakalar
/// ve tüm ekranlarda aynı dili konuşmamızı sağlar.
library;

/// Bir ürün analizinin veya tek bir kısıtlama kontrolünün sonucu.
enum AnalysisStatus {
  /// Kısıtlama ile doğrudan çelişen içerik veya beyan bulundu.
  conflict,

  /// "İz içerebilir / aynı tesiste üretilmiştir" uyarısı bulundu.
  traceWarning,

  /// Tanınmayan içerik, belirsiz kaynak veya eksik veri nedeniyle kesin
  /// değerlendirme yapılamadı.
  uncertain,

  /// Bilinen içeriklerde kısıtlama ile çelişki bulunamadı.
  /// Bu durum "kesin güvenli" anlamına gelmez.
  noConflictFound,
}

extension AnalysisStatusX on AnalysisStatus {
  String get labelTr => switch (this) {
    AnalysisStatus.conflict => 'Kısıtlamanızla çelişen içerik bulundu',
    AnalysisStatus.traceWarning => 'Çapraz bulaşma / iz uyarısı var',
    AnalysisStatus.uncertain => 'Belirsiz — etiketi kontrol edin',
    AnalysisStatus.noConflictFound => 'Bilinen içeriklerde çelişki bulunamadı',
  };

  String get shortLabelTr => switch (this) {
    AnalysisStatus.conflict => 'Çelişki var',
    AnalysisStatus.traceWarning => 'İz uyarısı',
    AnalysisStatus.uncertain => 'Belirsiz',
    AnalysisStatus.noConflictFound => 'Çelişki yok',
  };
}

/// Ürün verisinin yeterlilik seviyesi (içerik ve besin değeri için ayrı ölçülür).
enum DataQualityLevel { sufficient, partial, insufficient }

extension DataQualityLevelX on DataQualityLevel {
  String get labelTr => switch (this) {
    DataQualityLevel.sufficient => 'Veri yeterli',
    DataQualityLevel.partial => 'Veri kısmi',
    DataQualityLevel.insufficient => 'Veri yetersiz',
  };
}

/// Kullanıcı kısıtlamasının niteliği.
/// Alerji, intolerans, hastalık kaynaklı kısıtlama ve kişisel tercih
/// tasarım gereği birbirinden ayrı tutulur.
enum RestrictionKind { allergy, intolerance, medical, preference }

extension RestrictionKindX on RestrictionKind {
  String get labelTr => switch (this) {
    RestrictionKind.allergy => 'Alerji',
    RestrictionKind.intolerance => 'Gıda İntoleransı',
    RestrictionKind.medical => 'Hastalık Kaynaklı',
    RestrictionKind.preference => 'Kişisel Tercih',
  };

  String get descriptionTr => switch (this) {
    RestrictionKind.allergy =>
      'Bağışıklık tepkisine yol açabilen alerjenler (ör. fındık, yer fıstığı).',
    RestrictionKind.intolerance =>
      'Sindirim hassasiyeti oluşturan bileşenler (ör. laktoz).',
    RestrictionKind.medical =>
      'Çölyak gibi tıbbi durumlar nedeniyle kaçınılan bileşenler (ör. glüten).',
    RestrictionKind.preference =>
      'İsteğe bağlı beslenme tercihleri (ör. vegan, hurma yağı istememe).',
  };
}

/// Analizin hangi girdi yöntemiyle başlatıldığı.
enum AnalysisInputType { barcode, labelPhoto, manual }

extension AnalysisInputTypeX on AnalysisInputType {
  String get labelTr => switch (this) {
    AnalysisInputType.barcode => 'Barkod',
    AnalysisInputType.labelPhoto => 'Etiket Fotoğrafı',
    AnalysisInputType.manual => 'Manuel Giriş',
  };
}

/// Besin değerlerinin hangi ölçü birimine göre verildiğini belirtir.
/// 100 g, 100 ml ve porsiyon değerleri asla birbirine karıştırılmaz.
enum NutritionBasis { per100g, per100ml, perServing }

extension NutritionBasisX on NutritionBasis {
  String get labelTr => switch (this) {
    NutritionBasis.per100g => '100 g başına',
    NutritionBasis.per100ml => '100 ml başına',
    NutritionBasis.perServing => '1 porsiyon başına',
  };
}
