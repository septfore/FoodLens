# FoodWise – Teknik Analiz ve Mimari Tasarım (Aşama 0)

> [!NOTE]
> Bu belge yalnızca tasarım içindir. Henüz proje dosyası veya kod üretilmedi. Paket sürümleri, Gemini model adları ve Open Food Facts limitleri kodlama aşamasında güncel dokümantasyondan tekrar doğrulanacak.

---

## A. Mimari Değerlendirme

### A.1 Önerilen teknolojilerin tek tek değerlendirmesi

| Teknoloji | Karar | Gerekçe |
|---|---|---|
| **Flutter + Dart + Material 3** | ✅ Kalsın | Android Studio ile doğrudan uyumlu, ders kapsamına uygun. |
| **Google ML Kit (barkod + OCR)** | ✅ Kalsın, **cihazda** çalışsın | Ücretsiz, çevrimdışı çalışır, Türkçe karakterli Latin alfabesini tanır. Fotoğraf sunucuya hiç gönderilmez → gizlilik + maliyet avantajı. |
| **Gemini API** | ✅ Kalsın ama **rolü küçültülsün** ve **isteğe bağlı** olsun | Yalnızca etiket metnini yapılandırma/standartlaştırma yapar. Sistem Gemini olmadan da (daha az konforlu ama doğru) çalışabilmeli. |
| **Python + FastAPI** | ✅ Kalsın | Gemini anahtarını saklamak, AI çıktısını doğrulamak, kural motorunu tek yerde çalıştırmak ve OFF isteklerini önbelleklemek için **tek bir backend gerekli**. Python, kural motoru ve birim testleri için öğrenmesi kolay. |
| **Supabase + PostgreSQL** | ✅ Kalsın ama **yalnızca Auth + Postgres** | Kimlik doğrulamayı sıfırdan yazmaktan kurtarır. Storage, Realtime, Edge Functions **kullanılmasın**. |
| **Open Food Facts API** | ✅ Başlangıç kaynağı | Ücretsiz ve açık; ancak Türkiye ürün kapsamı sınırlı ve veri kalitesi değişken → “doğrulanmamış kaynak” olarak ele alınmalı. |

### A.2 Tespit edilen gereksiz karmaşıklıklar (ve sadeleştirmeler)

| Olası karmaşıklık | Neden gereksiz / riskli | Öneri |
|---|---|---|
| Fotoğrafı backend'e yükleyip Gemini Vision ile okumak | Maliyetli, yavaş, gizlilik riski; OCR zaten cihazda ücretsiz | OCR cihazda → kullanıcı düzeltir → backend'e **yalnızca metin** gider |
| Flutter'ın hem Supabase DB'ye hem FastAPI'ye veri için bağlanması | İki ayrı erişim yolu = iki ayrı güvenlik modeli, tutarsızlık | **“Tek kapı” kuralı:** Flutter veri için yalnızca FastAPI ile konuşur. Supabase SDK'sı Flutter'da **yalnızca giriş/çıkış** için kullanılır |
| Flutter'ın OFF'u doğrudan çağırması | Her cihaz ayrı rate-limit'e takılır, normalize etme ve veri yeterliliği hesaplama mantığı istemciye dağılır | OFF yalnızca backend'den, önbellekli çağrılır |
| Supabase Storage / Realtime / Edge Functions | MVP'de görüntü saklamıyoruz, canlı veri yok, backend zaten var | Kullanılmasın |
| Ayrı kural motoru servisi, Redis, kuyruk (Celery), mikroservis | Dönem projesi ölçeğinde fayda yok | Kural motoru FastAPI içinde düz bir Python modülü |
| Vektör DB / embedding ile alternatif önerisi | Açıklanabilirliği düşük, doğrulama zor | Aynı kategori + deterministik filtre + besin karşılaştırması |
| “Alternatif ürün ilişkileri” tablosu | İlişki kullanıcının kısıtlamasına göre değişir; önceden saklamak yanlış/eskimiş sonuç üretir | Sorgu anında hesaplansın (tablo MVP'de yok) |
| Clean Architecture (domain/use-case/entity katmanları), BLoC | Öğrenme yükü yüksek, dosya sayısı katlanır | Flutter'ın resmi mimari rehberindeki hafif MVVM: **View → ViewModel (ChangeNotifier) → Repository → ApiClient** |
| Gemini'nin içerik açıklamalarını serbest metin olarak yazması | Uydurma sağlık iddiası riski | Açıklamalar **veritabanındaki onaylı şablonlardan** gelsin; Gemini yalnızca kategori/eşleştirme önerisi yapsın |

### A.3 Değerlendirilen mimari seçenekleri

| Seçenek | Bileşenler | Artı | Eksi | Sonuç |
|---|---|---|---|---|
| **1. Önerilen tam yapı (olduğu gibi)** | Flutter + FastAPI + Supabase (tümü) + Gemini (görüntü+metin) + OFF | Her şey var | Sınırları belirsiz; çift erişim yolu; görüntü yükleme; maliyet | ❌ Fazla parça |
| **2. Backend'siz (Firebase AI Logic / istemci tarafı)** | Flutter + Firebase + Gemini | En az servis | Doğrulama ve kurallar istemcide; merkezi kural veritabanı ve OFF önbelleği zor; projenin iki önceliği zayıflar | ❌ Basit ama güvenilirlik hedefiyle çelişir |
| **3. Supabase-only (Edge Functions)** | Flutter + Supabase (Auth, DB, Deno/TypeScript fonksiyonları) | Tek platform | Kural motoru TypeScript/Deno'da; yerel test ve hata ayıklama öğrenci için daha zor; ikinci dil | ⚠️ Mümkün ama öğrenme maliyeti yüksek |
| **4. Sadeleştirilmiş “tek kapı” mimari** ⭐ | Flutter (ML Kit cihazda) → FastAPI → Supabase Postgres; Supabase Auth; Gemini ve OFF yalnızca backend'den | Net sorumluluklar, tek güvenlik noktası, test edilebilir kural motoru, Gemini çökse de çalışır | Bir backend'i ayrıca çalıştırmak/barındırmak gerekir | ✅ **Seçilen** |

**Seçim gerekçesi:** Seçenek 4, istenen tüm işlevleri karşılarken projenin iki önceliğini (güvenilir veri + güvenilir analiz) **tek bir yerde (backend)** toplar. Kural motoru saf Python fonksiyonu olduğu için `pytest` ile kolayca test edilir. Gemini “yardımcı” konumunda kalır; kararı her zaman deterministik kurallar verir.

### A.4 Nerede ne yapılır?

| İşlem | Cihaz (Flutter) | Backend (FastAPI) | Supabase |
|---|---|---|---|
| Barkod okuma | ✅ ML Kit (`mobile_scanner`) | | |
| OCR (metin çıkarma) | ✅ ML Kit Text Recognition | | |
| OCR metnini kullanıcıya düzelttirme | ✅ | | |
| Giriş / oturum | ✅ Supabase Auth SDK | JWT doğrulama | ✅ Auth |
| OFF sorgusu + önbellek + normalize etme | | ✅ | ürün tabloları |
| Veri yeterliliği hesaplama | | ✅ | |
| Gemini ile yapılandırma | | ✅ (anahtar `.env`'de) | |
| AI çıktısı şema doğrulaması | | ✅ Pydantic | |
| Alerjen / kısıtlama kontrolü (kural motoru) | | ✅ | kural tabloları |
| Alternatif ürün hesaplama | | ✅ | ürün + besin tabloları |
| Profil ve geçmiş saklama | (yalnızca gösterim) | ✅ | ✅ RLS'li tablolar |
| Sonuç gösterimi, kaynak ve belirsizlik rozetleri | ✅ | | |

### A.5 Veri akışı (özet)

1. Kullanıcı Supabase Auth ile giriş yapar → Flutter bir **JWT** alır.
2. Flutter her backend isteğine `Authorization: Bearer <JWT>` ekler. Backend JWT'yi Supabase'in açık anahtarlarıyla (JWKS) doğrular ve `user_id`'yi buradan çıkarır (istemcinin gönderdiği `user_id`'ye asla güvenmez).
3. Barkod → backend önce kendi DB'sine bakar, yoksa/eskiyse OFF'u çağırır, sonucu normalize edip kaydeder.
4. Etiket fotoğrafı → OCR cihazda → kullanıcı metni düzeltir/onaylar → backend'e **metin** gönderilir.
5. Backend: deterministik ön tarama → (gerekirse) Gemini → şema doğrulama → kural motoru → veri yeterliliği → sonuç.
6. Gemini'ye **yalnızca ürün etiket metni** gider. **Kullanıcının sağlık bilgisi Gemini'ye asla gönderilmez**; kişiye özel eşleştirme backend'de yapılır.

---

## B. Mimari Diyagram

```mermaid
flowchart LR
  subgraph Cihaz["Android Cihaz - Flutter Uygulaması"]
    UI["Arayüz - Material 3"]
    MLB["ML Kit Barkod"]
    MLO["ML Kit OCR"]
    AUTHSDK["Supabase Auth SDK - yalnızca giriş"]
  end

  subgraph Backend["FastAPI Backend"]
    API["REST API /v1"]
    PRE["Metin Normalizasyonu ve Deterministik Ön Tarama"]
    GEM["Gemini İstemcisi"]
    VAL["AI Çıktı Doğrulayıcı - Pydantic"]
    RULE["Kural Motoru - deterministik"]
    DQ["Veri Yeterliliği Hesaplayıcı"]
    ALT["Alternatif Öneri Servisi"]
    OFFC["OFF İstemcisi ve Önbellek"]
  end

  subgraph Supabase["Supabase"]
    SAUTH["Supabase Auth"]
    DB[("PostgreSQL + RLS")]
  end

  OFF["Open Food Facts API"]
  GAPI["Gemini API"]

  MLB --> UI
  MLO --> UI
  UI -- "giriş / oturum" --> AUTHSDK
  AUTHSDK --> SAUTH
  UI -- "HTTPS + JWT - yalnızca barkod ve metin" --> API
  API -. "JWT doğrulama - JWKS" .-> SAUTH
  API --> OFFC
  OFFC --> OFF
  API --> PRE
  PRE --> GEM
  GEM --> GAPI
  GEM --> VAL
  PRE --> RULE
  VAL --> RULE
  RULE --> DQ
  API --> ALT
  ALT --> RULE
  OFFC --> DB
  RULE --> DB
  API --> DB
```

---

## C. Proje ve Flutter Klasör Yapısı

### C.1 Depo (monorepo) yapısı

```text
FoodLens/                      ← mevcut çalışma klasörü (Git deposu)
├── mobile/                    ← Flutter projesi (Android Studio'da bu klasör açılır)
├── backend/                   ← FastAPI projesi
├── database/
│   ├── migrations/            ← sıralı .sql dosyaları (tablolar, RLS politikaları)
│   └── seed/                  ← alerjen listesi, eşanlamlılar, E-kodları (CSV)
├── docs/                      ← bu tasarım belgesi, ekran görüntüleri
├── .gitignore                 ← .env, build/, .venv/ vb.
└── README.md
```

Tek depoda olmasının nedeni: ders teslimi ve sürüm takibi kolaylaşır; mobil ve backend aynı API sözleşmesini paylaşır.

### C.2 Flutter (`mobile/lib`) yapısı — “özellik bazlı, hafif MVVM”

```text
lib/
├── main.dart                  ← uygulamayı başlatır (Supabase init, provider'lar)
├── app.dart                   ← MaterialApp.router, tema
├── config/
│   ├── env.dart               ← backend URL, Supabase URL/anon key (--dart-define ile)
│   ├── router.dart            ← go_router rota tanımları
│   └── theme.dart             ← Material 3 renk şeması
├── core/
│   ├── api_client.dart        ← tüm HTTP istekleri, JWT ekleme, hata dönüştürme
│   ├── api_exception.dart     ← anlaşılır hata türleri (ağ yok, 401, 404, 5xx)
│   └── widgets/               ← LoadingView, ErrorView, EmptyView,
│                                 DataQualityBadge, SourceChip, StatusBanner
├── models/                    ← JSON ↔ Dart sınıfları (Product, AnalysisResult,
│                                 Restriction, NutritionFacts, Alternative)
├── repositories/              ← ApiClient'ı kullanan ince katman
│   ├── product_repository.dart
│   ├── analysis_repository.dart
│   └── profile_repository.dart
├── services/
│   ├── auth_service.dart      ← Supabase Auth sarmalayıcı
│   └── ocr_service.dart       ← ML Kit OCR sarmalayıcı
└── features/                  ← her ekran: *_screen.dart (View) + *_view_model.dart
    ├── auth/                  ← giriş / kayıt / açık rıza ekranı
    ├── home/                  ← ana ekran: 3 giriş yolu (barkod, fotoğraf, manuel)
    ├── scan/                  ← barkod tarama + manuel barkod girişi
    ├── label_input/           ← fotoğraf çek/galeriden seç → OCR → metin düzeltme
    │                             + manuel içerik girişi (aynı düzeltme ekranı)
    ├── analysis/              ← sonuç ekranı ve alt widget'ları
    ├── alternatives/          ← alternatif ürün listesi ve karşılaştırma
    ├── history/               ← geçmiş analizler
    └── profile/               ← kısıtlamalar, hesap ve veri silme
test/                          ← model JSON testleri, ViewModel testleri, widget testleri
```

**Sorumluluklar:**
- **Screen (View):** Yalnızca arayüz çizer; ViewModel'deki durumu (yükleniyor / hata / boş / veri) gösterir.
- **ViewModel (`ChangeNotifier`):** Ekranın durumunu tutar, kullanıcı aksiyonlarını repository'ye iletir. İş kuralı içermez (kurallar backend'de).
- **Repository:** Backend çağrılarını model nesnelerine çevirir.
- **ApiClient:** Tek HTTP noktası; zaman aşımı, JWT, hata eşleme.

**Bilinçli olarak eklenmeyenler:** `domain/`, `usecases/`, `data/datasources/` katmanları; BLoC; kod üretimli (freezed) modeller. Gerekirse ileride eklenebilir.

**Planlanan paketler** (sürümler kodlama aşamasında kontrol edilecek): `go_router`, `provider`, `http`, `supabase_flutter`, `mobile_scanner`, `google_mlkit_text_recognition`, `image_picker`; test için `mocktail`.

> [!TIP]
> Emülatörde kamera ile barkod/etiket okumak zahmetlidir. Bu yüzden **manuel barkod girişi** ve **galeriden örnek etiket fotoğrafı** seçeneği hem kullanıcı özelliği hem de test kolaylığı sağlar. Kamera testleri gerçek cihazda yapılmalı.

### C.3 Backend (`backend/`) yapısı

```text
backend/
├── app/
│   ├── main.py                ← FastAPI uygulaması, router kayıtları
│   ├── config.py              ← .env okuma (pydantic-settings)
│   ├── auth.py                ← Supabase JWT doğrulama (JWKS)
│   ├── db.py                  ← PostgreSQL bağlantısı (psycopg 3, düz SQL)
│   ├── routers/               ← products.py, analyses.py, profile.py, alternatives.py
│   ├── schemas/               ← Pydantic istek/yanıt ve Gemini çıktı şemaları
│   └── services/
│       ├── off_client.py      ← OFF istemcisi (User-Agent, zaman aşımı, önbellek)
│       ├── text_normalizer.py ← Türkçe küçük harf (İ/ı), aksan katlama, bölme
│       ├── gemini_client.py   ← yapılandırılmış çıktı isteği + yeniden deneme
│       ├── rule_engine.py     ← deterministik kısıtlama kontrolü (saf fonksiyonlar)
│       ├── data_quality.py    ← veri yeterliliği seviyesi
│       └── alternatives.py
├── tests/                     ← pytest: kural motoru, normalizer, şema doğrulama
├── requirements.txt
└── .env.example               ← gerçek anahtar içermeyen şablon
```

---

## D. Veritabanı Tasarımı

### D.1 ER Diyagramı (MVP)

```mermaid
erDiagram
  PROFILES ||--o{ USER_RESTRICTIONS : "sahiptir"
  RESTRICTIONS |o--o{ USER_RESTRICTIONS : "seçilir"
  RESTRICTIONS ||--o{ INGREDIENT_RULES : "hedeflenir"
  INGREDIENTS ||--o{ INGREDIENT_RULES : "kural içerir"
  INGREDIENTS ||--o{ INGREDIENT_ALIASES : "eşanlamlı"
  PRODUCTS ||--o{ PRODUCT_INGREDIENTS : "içerir"
  INGREDIENTS |o--o{ PRODUCT_INGREDIENTS : "eşleşir"
  PRODUCTS ||--o{ NUTRITION_FACTS : "besin değeri"
  PRODUCTS ||--o{ PRODUCT_ALLERGEN_DECLARATIONS : "beyan"
  RESTRICTIONS ||--o{ PRODUCT_ALLERGEN_DECLARATIONS : "alerjen"
  PROFILES ||--o{ ANALYSES : "yapar"
  PRODUCTS |o--o{ ANALYSES : "konusu"
  PROFILES |o--o{ PRODUCTS : "özel ürün ekler"

  PROFILES {
    uuid id PK "auth.users.id"
    text display_name
    timestamptz health_consent_at "açık rıza zamanı"
    timestamptz created_at
  }
  RESTRICTIONS {
    text code PK "gluten, milk, lactose, peanut, vegan"
    text name_tr
    text group_type "allergen, substance, diet"
    boolean is_major_allergen "TGK 14 alerjen"
  }
  USER_RESTRICTIONS {
    uuid id PK
    uuid user_id FK
    text restriction_code FK "özel terimde null"
    text custom_term "kullanıcı tanımlı terim"
    text kind "allergy, intolerance, medical, preference"
    boolean warn_traces "iz uyarısı istensin mi"
    timestamptz created_at
  }
  INGREDIENTS {
    int id PK
    text canonical_key UK "wheat_flour"
    text name_tr
    text e_number
    text function_category "emulsifier, sweetener, ..."
    text explanation_tr "onaylı kısa açıklama"
    text source_ref
    boolean reviewed
  }
  INGREDIENT_ALIASES {
    int id PK
    int ingredient_id FK
    text alias_normalized UK
    text lang "tr, en"
  }
  INGREDIENT_RULES {
    int id PK
    int ingredient_id FK
    text restriction_code FK
    text relation "contains, possible"
    text note_tr
    text source_ref
  }
  PRODUCTS {
    uuid id PK
    text barcode "sahipsizlerde benzersiz"
    text name
    text brand
    text category_tag
    numeric quantity_value
    text quantity_unit "g, ml"
    text ingredients_text
    text ingredients_lang
    text nutriscore_grade
    int nova_group
    text source "off, user_label, curated"
    uuid owner_user_id FK "kullanıcı eklediyse"
    text ingredient_data_quality "sufficient, partial, insufficient"
    text nutrition_data_quality
    text verification "unverified, curated"
    jsonb source_meta "OFF last_modified, states"
    timestamptz fetched_at
  }
  PRODUCT_INGREDIENTS {
    uuid id PK
    uuid product_id FK
    int ingredient_id FK "tanınmadıysa null"
    text raw_text
    int position
    int parent_position "alt içerik için"
    numeric percent
    text match_method "alias, off_taxonomy, ai, none"
  }
  NUTRITION_FACTS {
    uuid id PK
    uuid product_id FK
    text basis "per_100g, per_100ml, per_serving"
    numeric serving_size
    text serving_unit
    numeric energy_kcal
    numeric fat_g
    numeric saturated_fat_g
    numeric carbohydrates_g
    numeric sugars_g
    numeric fiber_g
    numeric protein_g
    numeric salt_g
    text source
  }
  PRODUCT_ALLERGEN_DECLARATIONS {
    uuid id PK
    uuid product_id FK
    text restriction_code FK
    text type "contains, traces"
    text source "off_tags, label_text, curated"
  }
  ANALYSES {
    uuid id PK
    uuid user_id FK
    uuid product_id FK "null olabilir"
    text input_type "barcode, label_photo, manual"
    text input_text
    text overall_status
    jsonb result "o anki sonucun anlık görüntüsü"
    text rules_version
    text ai_status "used, skipped, failed"
    timestamptz created_at
  }
```

### D.2 Tabloların gerekçeleri

| Tablo | Neden gerekli? | MVP? |
|---|---|---|
| `profiles` | Supabase `auth.users` ile 1-1; yalnızca minimum bilgi + açık rıza zamanı. Doğum tarihi, cinsiyet, kilo vb. **tutulmaz**. | ✅ |
| `restrictions` | Kısıtlama **kataloğu** (14 ana alerjen + laktoz + vegan vb.). Serbest metin yerine kod kullanmak eşleştirmeyi deterministik yapar. | ✅ |
| `user_restrictions` | Kullanıcının seçtiği kısıtlamalar. `kind` sütunu **alerji / intolerans / hastalık kaynaklı / tercih** ayrımını yapar (ör. “gluten” çölyak için `medical`, başka biri için `preference` olabilir). `custom_term` kullanıcı tanımlı kısıtlamalar içindir ve yalnızca metin eşleşmesiyle (daha düşük güvenle) kontrol edilir. Hastalık adı / serbest tıbbi not **istenmez**. | ✅ |
| `ingredients` | **Kendi doğrulanmış içerik sözlüğümüz.** Açıklamalar buradan gelir, Gemini'den değil. | ✅ |
| `ingredient_aliases` | “buğday unu”, “wheat flour”, “irmik” gibi yazımları aynı içeriğe bağlar. **En uzun eşleşme önce** kuralı ile “hindistan cevizi sütü”nün “süt” sanılması engellenir (kendi kaydı vardır, süt kuralı yoktur). | ✅ |
| `ingredient_rules` | **Asıl kural tablosu:** içerik → kısıtlama. `contains` = kesin çelişki, `possible` = kaynağa bağlı (ör. lesitin → soya olabilir) → belirsizlik. Ayrı bir “kural motoru tablosu”na gerek kalmaz. | ✅ |
| `products` | OFF önbelleği + kullanıcının etiketten eklediği ürünler. `source`, `verification`, iki ayrı veri kalitesi sütunu ve `source_meta` ile **kaynak ve yeterlilik izlenebilir**. Kullanıcı kaynaklı ürünler `owner_user_id` ile **özeldir**, başkalarına ve alternatif havuzuna girmez. | ✅ |
| `product_ingredients` | Ürünün ayrıştırılmış içerik listesi; tanınmayan içerikler `ingredient_id = null` ile **açıkça** saklanır. | ✅ |
| `nutrition_facts` | Her `basis` ayrı satır → 100 g, 100 ml ve porsiyon **asla karışmaz**. | ✅ |
| `product_allergen_declarations` | Üreticinin/OFF'un **beyan ettiği** alerjenler ve “iz içerebilir” bilgisi. Bizim türettiğimiz sonuçtan ayrı tutulur; çapraz kontrol sağlar. | ✅ |
| `analyses` | Geçmiş. Sonuç `jsonb` anlık görüntü olarak saklanır çünkü ürün verisi ve kurallar zamanla değişir; `rules_version` hangi kural sürümüyle üretildiğini gösterir. | ✅ |

**MVP'de gereksiz bulunan / ertelenen tablolar:**

| Tablo | Karar |
|---|---|
| `alternative_products` (ilişki tablosu) | ❌ Gerek yok – sorgu anında hesaplanır. |
| `categories` | ❌ OFF `categories_tags` metin olarak yeterli. |
| `ai_parse_cache` | ⏳ İsteğe bağlı; Gemini maliyeti artarsa (metin hash'i → doğrulanmış çıktı). |
| `product_reports` (kullanıcı hata bildirimi) | ⏳ Sonraki sürüm. |
| `users` (ayrı tablo) | ❌ Supabase `auth.users` + `profiles` yeterli. |

**Güvenlik (RLS):** Tüm tablolarda RLS açık. Flutter tablolara doğrudan erişmediği için istemci rolleri için politika tanımlanmaz (varsayılan: erişim yok). Backend sunucu tarafı bağlantı bilgisiyle erişir ve her sorguda `user_id = JWT'den gelen kimlik` filtresi uygular. RLS burada “ikinci savunma hattı”dır.

---

## E. API Tasarımı

**Genel kurallar:** Temel yol `/v1`; tüm uç noktalar (sağlık kontrolü hariç) `Authorization: Bearer <Supabase JWT>` ister; tüm yanıtlar JSON; hatalar tek biçimde döner:

```json
{ "error": { "code": "PRODUCT_NOT_FOUND", "message": "Ürün Open Food Facts'te bulunamadı.", "suggested_action": "SCAN_LABEL" } }
```

### E.1 Uç nokta listesi

| Metot | Yol | Amaç |
|---|---|---|
| GET | `/v1/health` | Backend ayakta mı? (kimlik gerekmez) |
| GET | `/v1/restrictions` | Kısıtlama kataloğu (profil ekranı için) |
| GET | `/v1/me/profile` | Profil + kısıtlamalar |
| PUT | `/v1/me/restrictions` | Kısıtlama listesini tamamen değiştir |
| POST | `/v1/me/consent` | Sağlık verisi açık rızası ver / geri çek |
| DELETE | `/v1/me` | Hesabı ve tüm verileri sil (KVKK) |
| GET | `/v1/products/{barcode}` | Barkodla ürün bilgisi (kişisel analiz olmadan) |
| POST | `/v1/analyses` | **Tek analiz uç noktası:** barkod, etiket fotoğrafı (OCR metni) veya manuel metin |
| GET | `/v1/analyses?limit=20&cursor=...` | Geçmiş listesi |
| GET | `/v1/analyses/{id}` | Geçmiş analiz detayı |
| DELETE | `/v1/analyses/{id}` | Geçmişten sil |
| GET | `/v1/products/{barcode}/alternatives?limit=5` | Kullanıcıya göre filtrelenmiş alternatifler |

> [!NOTE]
> “Fotoğraftan analiz” için ayrı bir görüntü yükleme uç noktası **yoktur**. OCR cihazda yapılır, kullanıcı metni onaylar ve aynı `POST /v1/analyses` uç noktasına `input_type: "label_photo"` ile metin gönderilir. Üç ayrı analiz uç noktası yerine tek uç nokta: daha az kod, tek doğrulama yolu.

### E.2 Örnekler

**Barkodla ürün bilgisi** – `GET /v1/products/8690000000000`

```json
{
  "barcode": "8690000000000",
  "name": "Kakaolu Bisküvi",
  "brand": "Örnek Marka",
  "category_tag": "en:cocoa-biscuits",
  "quantity": { "value": 150, "unit": "g" },
  "ingredients_text": "Buğday unu, şeker, bitkisel yağ (palm), kakao (%4), emülgatör (soya lesitini), kabartıcı (sodyum bikarbonat), tuz. Fındık ve süt içerebilir.",
  "declared_allergens": [
    { "code": "gluten", "type": "contains", "source": "off_tags" },
    { "code": "soy", "type": "contains", "source": "off_tags" },
    { "code": "nuts", "type": "traces", "source": "off_tags" },
    { "code": "milk", "type": "traces", "source": "off_tags" }
  ],
  "nutrition": [
    { "basis": "per_100g", "energy_kcal": 480, "fat_g": 20, "saturated_fat_g": 9.5, "sugars_g": 30, "salt_g": 0.6, "protein_g": 6 }
  ],
  "scores": { "nutriscore_grade": "e", "nova_group": 4, "source": "open_food_facts" },
  "data_quality": { "ingredients": "sufficient", "nutrition": "partial", "issues": ["fiber_missing"] },
  "source": {
    "type": "open_food_facts",
    "verification": "unverified",
    "url": "https://world.openfoodfacts.org/product/8690000000000",
    "last_modified": "2026-03-14T10:20:00Z",
    "attribution": "Veriler Open Food Facts katkıcılarına aittir (ODbL)."
  }
}
```

**Analiz** – `POST /v1/analyses`

```json
// İstek: barkod
{ "input_type": "barcode", "barcode": "8690000000000", "save_to_history": true }

// İstek: etiket fotoğrafı (OCR sonrası kullanıcının onayladığı metin)
{ "input_type": "label_photo", "barcode": "8690000000000", "product_name": "Kakaolu Bisküvi",
  "ingredients_text": "Buğday unu, şeker, ...", "text_confirmed_by_user": true, "save_to_history": true }

// İstek: manuel giriş
{ "input_type": "manual", "ingredients_text": "Pirinç unu, mısır nişastası, şeker", "save_to_history": false }
```

```json
// Yanıt (kullanıcı: çölyak = medical/gluten, fındık = allergy, warn_traces = true)
{
  "analysis_id": "3f1c...",
  "overall_status": "CONFLICT",
  "status_label_tr": "Kısıtlamalarınızla çelişen içerik bulundu",
  "restriction_findings": [
    {
      "restriction": "gluten", "kind": "medical", "status": "CONFLICT",
      "evidence": [
        { "matched_text": "Buğday unu", "ingredient": "wheat_flour", "rule": "contains",
          "match_method": "alias", "source": "label_text" },
        { "declared": "contains", "source": "off_tags" }
      ]
    },
    {
      "restriction": "nuts", "kind": "allergy", "status": "TRACE_WARNING",
      "evidence": [ { "matched_text": "Fındık ... içerebilir", "rule": "traces", "source": "label_text" } ]
    }
  ],
  "ingredients": [
    { "raw": "emülgatör (soya lesitini)", "canonical": "soy_lecithin", "function_category": "emulsifier",
      "explanation_tr": "Emülgatör: yağ ve suyun karışık kalmasını sağlar.", "explanation_source": "curated",
      "recognized": true }
  ],
  "unknown_ingredients": [],
  "data_quality": { "ingredients": "sufficient", "nutrition": "partial", "issues": ["fiber_missing"] },
  "sources": [ { "type": "open_food_facts", "verification": "unverified" } ],
  "ai": { "status": "skipped", "reason": "deterministic_parse_complete" },
  "rules_version": "2026.12.1",
  "disclaimer_tr": "Bu değerlendirme etiket verisine dayanır, tıbbi tavsiye değildir. Ürün ambalajını her zaman kontrol edin."
}
```

**Profil kısıtlamaları** – `PUT /v1/me/restrictions`

```json
{
  "restrictions": [
    { "restriction_code": "gluten", "kind": "medical", "warn_traces": true },
    { "restriction_code": "lactose", "kind": "intolerance", "warn_traces": false },
    { "custom_term": "tarçın", "kind": "preference", "warn_traces": false }
  ]
}
```
Yanıt: `200` + güncel profil. Açık rıza verilmemişse `403 { "error": { "code": "HEALTH_CONSENT_REQUIRED" } }`.

**Alternatifler** – `GET /v1/products/8690000000000/alternatives?limit=5`

```json
{
  "category_tag": "en:cocoa-biscuits",
  "comparison_basis": "per_100g",
  "alternatives": [
    {
      "barcode": "8690000000001", "name": "Glütensiz Kakaolu Bisküvi",
      "status_for_user": "NO_CONFLICT_FOUND",
      "data_quality": { "ingredients": "sufficient", "nutrition": "sufficient" },
      "nutrition_diff": { "sugars_g": -8.0, "saturated_fat_g": -2.1, "salt_g": 0.1 },
      "notes_tr": ["Etiket üzerinde çapraz bulaşma bilgisi bulunamadı."]
    }
  ],
  "excluded_count": { "conflict": 6, "uncertain": 4, "insufficient_data": 9 },
  "message_tr": "Bu liste bir karşılaştırmadır; güvenlik garantisi değildir."
}
```
Yeterli aday yoksa: `alternatives: []` ve `message_tr: "Yeterli veriye sahip uygun alternatif bulunamadı."`

**Geçmiş** – `GET /v1/analyses?limit=20` → `{ "items": [ { "analysis_id", "product_name", "overall_status", "input_type", "created_at" } ], "next_cursor": "..." }`

---

## F. Analiz Mekanizması

### F.1 Temel ilkeler (önerdiğin yaklaşıma eklediğim iyileştirmeler)

Önerdiğin yaklaşım (OCR → kullanıcı düzeltmesi → Gemini → backend doğrulaması → deterministik kurallar) **doğru yönde ama tek başına yeterli değil**. Şu ilkeleri ekliyorum:

1. **Çift yol (Gemini'den bağımsız tarama):** Ham metin, Gemini'ye gitmeden önce eşanlamlı sözlüğüyle **doğrudan** taranır. Gemini bir alerjeni atlasa bile ham tarama yakalar.
2. **“AI riski artırabilir, azaltamaz” (monotonluk) kuralı:** Gemini çıktısı yeni bir uyarı ekleyebilir; ama deterministik taramanın bulduğu bir uyarıyı **kaldıramaz** ve tanınmayan bir içeriği tek başına “sorunsuz” yapamaz. Yalnızca AI ile tanımlanan içerikler `match_method: "ai"` olarak işaretlenir ve alerji/hastalık kısıtlamalarında sonucu en fazla `UNCERTAIN` seviyesine indirebilir, `NO_CONFLICT_FOUND`'a çıkaramaz.
3. **Dayanak (grounding) kontrolü:** Gemini'nin döndürdüğü her içerik için `source_text` alanı, girdi metninde (normalize edilmiş hâliyle) gerçekten bulunmalı. Bulunmayan = uydurma → atılır.
4. **Kaynakların birleşimi (en temkinli sonuç):** Etiket metni + OFF `allergens_tags` / `traces_tags` + OFF içerik taksonomisi birleştirilir. Kaynaklardan biri alerjen diyorsa sonuç çelişkidir; kaynaklar çelişirse bu kullanıcıya gösterilir.
5. **Açıklamalar veritabanından:** İçerik işlevi açıklamaları (`explanation_tr`) onaylı sözlükten gelir. Gemini serbest metin açıklama **yazmaz** (MVP'de). Böylece uydurma sağlık iddiası riski yapısal olarak ortadan kalkar.
6. **Gemini'ye kişisel veri gitmez:** Yalnızca etiket metni gönderilir.
7. **Gemini yalnızca gerektiğinde çağrılır:** OFF'tan gelen, tamamen ayrıştırılabilen ürünlerde Gemini atlanır → maliyet ve hata yüzeyi azalır.
8. **Türkçe metin normalizasyonu:** `İ/ı` küçük harf dönüşümü özel ele alınır; ikinci aşamada aksan katlama (ğ→g, ş→s…) ile OCR hataları (“bugday”) yakalanır.

### F.2 Sonuç durumları (kullanıcıya gösterilen dil)

| Durum | Anlam | Arayüz | Kural |
|---|---|---|---|
| `CONFLICT` | Kısıtlamayla çelişen içerik/beyan bulundu | Kırmızı | `contains` kuralı veya `contains` beyanı |
| `TRACE_WARNING` | “İz içerebilir / aynı tesiste üretilmiştir” ifadesi var | Turuncu | `warn_traces = true` ise |
| `UNCERTAIN` | Tanınmayan içerik, `possible` kuralı (kaynağa bağlı), onaylanmamış OCR, eksik içerik listesi | Sarı/gri | Veri eksikliği **asla** güvenli sayılmaz |
| `NO_CONFLICT_FOUND` | **Bilinen** içeriklerde çelişki bulunamadı | Nötr (yeşil “güvenli” rozeti **yok**) | Tüm içerikler tanındı + metin onaylı + `possible` eşleşme yok |

Genel durum, kısıtlama bazlı durumların en kötüsüdür: `CONFLICT > TRACE_WARNING > UNCERTAIN > NO_CONFLICT_FOUND`. “Güvenli” kelimesi arayüzde hiç kullanılmaz. Çapraz bulaşma ifadesi yoksa “Etiket üzerinde çapraz bulaşma bilgisi bulunamadı” notu **her zaman** gösterilir.

İçerik listesi hiç yoksa analiz yapılmaz: “Ürün bulundu ancak içerik listesi yok. Etiketi fotoğraflayarak devam edebilirsiniz.”

### F.3 Akış adımları

1. **Girdi:** barkod / OCR metni (kullanıcı onaylı) / manuel metin.
2. **Ürün verisi (barkodda):** DB önbelleği → yoksa veya eskiyse OFF → normalize et → kaydet. OFF'ta bulunamazsa → `PRODUCT_NOT_FOUND` + “etiketi tara” yönlendirmesi (barkod korunur).
3. **Normalizasyon:** Türkçe küçük harf, boşluk/noktalama temizliği, “içerebilir / eser miktarda / aynı tesiste” cümlelerinin ayrılması.
4. **Deterministik ayrıştırma:** virgül/parantez ile bölme, alt içerikler, yüzdeler; eşanlamlı sözlüğü + OFF taksonomisi ile eşleştirme (en uzun eşleşme önce); **ham metin taraması**.
5. **Gemini (yalnızca tanınmayan parça varsa veya metin OCR/manuel ise):** yapılandırılmış JSON çıktısı (sıcaklık 0, JSON şeması zorunlu, zaman aşımı, 1 yeniden deneme).
6. **Doğrulama:** Pydantic şeması + enum kontrolleri + dayanak kontrolü + kanonik adların sözlükte var olması. Geçersiz çıktı → AI sonucu atılır, `ai.status = "failed"`, analiz deterministik sonuçla devam eder.
7. **Kural motoru:** kullanıcının kısıtlamaları × içerik kuralları × beyanlar → kısıtlama bazlı durum + kanıt listesi.
8. **Veri yeterliliği:** içerik ve besin değeri için ayrı seviye + eksik listesi.
9. **Genel değerlendirme:** OFF Nutri-Score / NOVA / katkı maddesi sayısı **kaynağıyla birlikte** (kendi sağlık puanımızı uydurmayız).
10. **Kayıt ve yanıt:** `analyses` tablosuna anlık görüntü + yanıt.

**Gemini çıktı şeması (taslak):**

```json
{
  "ingredients": [
    { "source_text": "emülgatör (soya lesitini)", "normalized_name_tr": "soya lesitini",
      "e_number": "E322", "function_category": "emulsifier", "parent_index": null, "percent": null }
  ],
  "trace_statements": ["fındık ve süt içerebilir"],
  "unreadable_segments": ["b?gd?y"],
  "detected_language": "tr"
}
```
Şemada serbest “açıklama”, “sağlık etkisi”, “güvenli mi” gibi alanlar **bilinçli olarak yoktur**.

### F.4 Sıra diyagramı

```mermaid
sequenceDiagram
  actor K as Kullanıcı
  participant F as Flutter
  participant B as FastAPI
  participant D as PostgreSQL
  participant O as Open Food Facts
  participant G as Gemini

  K->>F: Barkod tarar veya etiket fotoğrafı çeker
  alt Etiket fotoğrafı
    F->>F: ML Kit OCR cihazda
    F->>K: Metni göster ve düzelttir
    K->>F: Metni onaylar
  end
  F->>B: POST /v1/analyses + JWT
  B->>B: JWT doğrula ve user_id çıkar
  opt Barkod girdisi
    B->>D: Ürün önbellekte mi
    alt Yok veya eski
      B->>O: Ürün sorgusu - User-Agent ile
      O-->>B: Ürün verisi veya bulunamadı
      B->>D: Normalize edip kaydet
    end
  end
  B->>B: Normalizasyon, ayrıştırma, ham metin taraması
  opt Tanınmayan içerik veya OCR/manuel metin
    B->>G: Yalnızca etiket metni - JSON şeması
    G-->>B: Yapılandırılmış JSON
    B->>B: Şema ve dayanak doğrulaması
  end
  B->>D: Kullanıcı kısıtlamaları ve içerik kuralları
  B->>B: Kural motoru ve veri yeterliliği
  B->>D: Analizi geçmişe kaydet
  B-->>F: Sonuç, kanıtlar, kaynaklar, belirsizlikler
  F-->>K: Durum, uyarılar, kaynak rozetleri
```

---

## Ürün Verisi: Open Food Facts İncelemesi

| Konu | Bulgular ve kararlar |
|---|---|
| **Barkod sorgusu** | `GET https://world.openfoodfacts.org/api/v2/product/{barcode}?fields=...` – yalnızca gereken alanlar istenir (`product_name`, `brands`, `quantity`, `product_quantity_unit`, `categories_tags`, `ingredients_text_tr`, `ingredients_text`, `ingredients`, `allergens_tags`, `traces_tags`, `nutriments`, `nutrition_data_per`, `serving_size`, `nutriscore_grade`, `nova_group`, `states_tags`, `last_modified_t`). |
| **İçerik listesi** | Önce `ingredients_text_tr`, yoksa başka dil (dil bilgisi saklanır; Türkçe olmayan metinde İngilizce eşanlamlılar devreye girer). OFF'un `ingredients` dizisi taksonomi kimlikleri (`en:wheat-flour`) verir → ek deterministik kaynak. |
| **Alerjenler** | `allergens_tags` (içerir) ve `traces_tags` (iz). Kısmen katkıcı girişli, kısmen OFF'un kendi çıkarımı → **doğrulanmamış** kabul edilir, bizim taramamızla birleştirilir. |
| **Besin değerleri** | `nutriments` içindeki `_100g` ve `_serving` anahtarları. **Dikkat:** OFF'ta `_100g` sıvılarda 100 ml anlamına gelir → `product_quantity_unit` ile `per_100g` / `per_100ml` ayrımı bizde yapılır. Porsiyon değerleri ayrı satır. Birimi belirlenemeyen değer karşılaştırmaya alınmaz. |
| **Veri eksikliği/hatası** | `states_tags` (ör. `en:ingredients-completed`) ve boş alanlar veri yeterliliği hesabına girer. Türkiye ürün kapsamı sınırlı olduğu için **etiket fotoğrafı yolu birincil yol kadar önemli**. |
| **Kullanım koşulları** | Her istekte tanımlayıcı `User-Agent` zorunlu (ör. `FoodWise/0.1 (Android; iletisim@ornek.com)`). Düşük hız sınırları var (arama dakikada ~10 istek; ürün sorgusunda da sınır var – kodlamada güncel değer doğrulanacak). Toplu veri için arama API'si değil, resmi veri dökümleri kullanılmalı. Anlık (yazarken arama) özelliği yapılmamalı. |
| **Lisans ve atıf** | Veritabanı **ODbL**: uygulamada görünür atıf zorunlu (“Veriler: Open Food Facts”). Türetilmiş veritabanı **yayımlanırsa** aynı lisansla paylaşılmalı. Ürün görselleri **CC BY-SA**. Önbellek tablomuz OFF verisi içerdiği için bu koşul belgelenecek. |
| **Ürün bulunamazsa** | `PRODUCT_NOT_FOUND` → kullanıcı etiketi fotoğraflar → onaylanan metinle analiz → ürün `source = user_label`, `owner_user_id` ile **kullanıcıya özel** kaydedilir; başkalarına gösterilmez, alternatif havuzuna girmez. (İleride: OFF'a katkı bağlantısı.) |

**Kendi doğrulanmış veri tabanımız:** Evet, gerekli – ama ürün düzeyinde değil, **içerik ve kural düzeyinde**. Türk Gıda Kodeksi Etiketleme Yönetmeliği'ndeki 14 alerjen grubu, bunların Türkçe/İngilizce eşanlamlıları (ör. glüten için buğday, arpa, çavdar, yulaf, irmik, malt, bulgur, kuskus…), yaygın E-kodları ve işlev kategorileri `database/seed/` altında CSV olarak tutulur ve sürümlenir (`rules_version`). Bu, projenin “güvenilirlik” iddiasının asıl dayanağıdır ve öğrenci ölçeğinde yönetilebilir boyuttadır (birkaç yüz satır).

---

## Alternatif Ürün Önerisi Mekanizması

1. Ürünün **en özel** OFF kategorisi alınır. Kategori yoksa → öneri yapılmaz.
2. Aday havuzu: yerel DB'deki aynı kategorideki ürünler; yalnızca `source ∈ {off, curated}`, içerik listesi var, içerik veri kalitesi `sufficient`, aynı miktar birimi (g ↔ g, ml ↔ ml).
3. Her aday **aynı kural motorundan** kullanıcının profiliyle geçirilir. `CONFLICT`, `UNCERTAIN` ve (`warn_traces` açıksa) `TRACE_WARNING` olanlar elenir.
4. Kalanlar yalnızca **aynı temelde** (`per_100g` veya `per_100ml`) besin değerleriyle karşılaştırılır; sıralama ölçütü (ör. Nutri-Score, sonra şeker/doymuş yağ/tuz) şeffaf biçimde gösterilir.
5. Aday yoksa: “Yeterli veriye sahip uygun alternatif bulunamadı.”
6. Arayüz metni: “karşılaştırma”, “daha sağlıklı / güvenli” değil.

**Aday havuzunun doldurulması:** OFF hız sınırları nedeniyle anlık arama yapılmaz. Demo için 3–4 kategori (ör. bisküvi, çikolata, süt ürünleri, ekmek) sınırlı bir tohum betiğiyle (Türkiye ürünleri filtresiyle, hız sınırına uyarak) bir kez yüklenir; kullanıcı sorgularıyla havuz zamanla büyür.

> [!NOTE]
> **Gelecek Geliştirme Notu (Marka Bazlı Aynı Ürün Karşılaştırması):** Geniş kategori karşılaştırmasına ek olarak, aynı ürün tipindeki ve paket boyutundaki farklı markaların (ör. *200 ml Sade Süt* için Marka A vs Marka B) hem sayısal besin farkları hem de deterministik içerik/katkı farkları (*"yağ daha az, palm yağı / E-kod yok"*) üzerinden karşılaştırılması ve kullanıcının kendi marka veri setini oluşturma altyapısı [marka_bazli_karsilastirma_notu.md](marka_bazli_karsilastirma_notu.md) belgesinde ayrıntılı olarak tasarlanmıştır.

---

## Kişisel Veri ve KVKK Tasarımı

- Alerji, intolerans ve hastalık bilgisi KVKK'ya göre **özel nitelikli kişisel veridir** → kayıt öncesi **aydınlatma metni + açık rıza** ekranı; rıza geri çekilebilir.
- **Veri minimizasyonu:** yalnızca kısıtlama kodları ve türü; hastalık adı, ilaç, doktor notu, doğum tarihi, cinsiyet, kilo **istenmez**. Serbest metin yalnızca “kaçınılacak içerik” terimi için.
- **Erişim kontrolü:** JWT + backend'de kullanıcı filtresi + RLS. Gemini ve OFF'a kullanıcı verisi gitmez.
- **Silme hakkı:** `DELETE /v1/me` tüm profil, kısıtlama ve geçmişi siler.
- **Loglama:** JWT, profil ve kısıtlama içeriği loglanmaz.
- **Yurt dışına aktarım:** Supabase sunucuları yurt dışındadır (AB bölgesi seçilmeli). Gerçek kullanıcıya açılacaksa bu ayrıca hukuki değerlendirme ister; **ders projesi kapsamında test/sahte verilerle** çalışılmalı ve bu README'de belirtilmeli.
- **Gemini ücretsiz katmanı:** Gönderilen içerik Google tarafından ürün iyileştirme için kullanılabilir → bu yüzden yalnızca etiket metni gönderilir.

---

## G. Risk Analizi

| # | Risk | Önem | Çözüm |
|---|---|---|---|
| 1 | **Alerjenlerin gözden kaçması** | 🔴 Kritik | Çift yol tarama (ham metin + ayrıştırma), kaynak birleşimi (etiket + OFF beyanı + taksonomi), kapsamlı eşanlamlı sözlüğü, AI'nın uyarı kaldıramaması, alerjen başına birim testleri |
| 2 | **Hastalığa özgü yanlış değerlendirme** (ör. çölyak) | 🔴 Kritik | Yalnızca tanımlı kısıtlama kodları değerlendirilir; hastalığa özgü klinik eşik/miktar yorumu yapılmaz; “glütensiz” ibaresi kanıt olarak gösterilir ama içerik çelişkisini ezmez; sabit tıbbi uyarı metni |
| 3 | **Sağlık verilerinin gizliliği** | 🔴 Kritik | Açık rıza, minimizasyon, silme hakkı, log politikası, Gemini'ye kişisel veri göndermeme, test verisiyle demo |
| 4 | **Yetkisiz veri erişimi** | 🔴 Kritik | JWT doğrulama (JWKS), kimliği yalnızca JWT'den alma, RLS varsayılan-red, servis anahtarı yalnızca backend `.env`'de, HTTPS, `.env` Git dışında, temel hız sınırı |
| 5 | **Gemini'nin uydurma bilgi üretmesi** | 🟠 Yüksek | Rol daraltma, JSON şeması + enum, dayanak kontrolü, sözlükte olmayan kanonik adların reddi, serbest açıklama yok, sıcaklık 0, başarısızlıkta deterministik sonuca dönüş |
| 6 | **OCR'nin yanlış okuması** | 🟠 Yüksek | Zorunlu kullanıcı onay/düzeltme ekranı, okunamayan parçaların vurgulanması, aksan katlamalı eşleştirme, onaylanmamış metinde sonuç en iyi ihtimalle `UNCERTAIN` |
| 7 | **Eksik veya hatalı ürün verisi** | 🟠 Yüksek | Kaynak + doğrulama durumu + iki boyutlu veri yeterliliği her ekranda; eksik veri asla güvenli değil; kullanıcıdan etiket karşılaştırması istenmesi; OFF `last_modified` gösterimi |
| 8 | **Çapraz bulaşma bilgisinin bulunmaması** | 🟠 Yüksek | “İz bilgisi bulunamadı” notu her zaman gösterilir; `warn_traces` kullanıcı tercihi; iz ifadesi kalıpları (içerebilir, eser miktarda, aynı tesiste) deterministik yakalanır |
| 9 | **Yanlış alternatif önerisi** | 🟠 Yüksek | Adaylar aynı kural motorundan geçer; yalnızca doğrulanmış kaynak + yeterli veri; birim eşleşmesi; “karşılaştırma, garanti değil” metni; yeterli veri yoksa öneri yok |
| 10 | **Türkiye ürünlerinin OFF'ta az bulunması** | 🟠 Yüksek | Etiket fotoğrafı yolunun birinci sınıf özellik olması; kullanıcıya özel ürün kaydı |
| 11 | **API bağlantısının kesilmesi** (backend/OFF/Gemini) | 🟡 Orta | Zaman aşımları, anlaşılır hata ekranları, yeniden dene butonu; OFF önbelleği; Gemini yoksa deterministik mod; çevrimdışıyken analiz yapılmaz (yanlış sonuç yerine açık mesaj) |
| 12 | **Gemini maliyeti ve kotası** | 🟡 Orta | Yalnızca gerektiğinde çağrı, metin hash önbelleği, kullanıcı başına günlük limit, Flash sınıfı model, kota aşımında deterministik mod |
| 13 | **OFF hız sınırına takılma** | 🟡 Orta | Backend önbelleği, alan filtresi, anlık arama yok, tohum betiği yavaş ve tek seferlik |

---

## H. Geliştirme Yol Haritası (revize)

Önerdiğin sırayı iki noktada değiştiriyorum:
- **Backend iskeleti öne alındı (Aşama 2):** Barkod sorgusu ve profil zaten backend üzerinden çalışacağı için backend'i 6. aşamada eklemek, önceki aşamaları yeniden yazmayı gerektirirdi.
- **Kural motoru Gemini'den önce (Aşama 5 → 7):** Güvenilirliğin temeli deterministik kurallar. Gemini, çalışan ve test edilmiş bir kural motorunun üstüne “iyileştirme” olarak eklenir.

| Aşama | İçerik | Bitti sayılma ölçütü / Test |
|---|---|---|
| 0 | Ortam: Flutter SDK, Android Studio, emülatör, Python, Git, `.gitignore` | `flutter doctor` temiz; boş repo |
| 1 | Flutter iskeleti, tema, `go_router` navigasyon, **sahte verili** ekranlar (ana, sonuç, profil, geçmiş) | Emülatörde tüm ekranlar arası geçiş; yükleniyor/hata/boş durum widget'ları |
| 2 | FastAPI iskeleti (`/v1/health`), Flutter `ApiClient`, emülatörden `10.0.2.2` ile bağlantı | Uygulamada “backend bağlı” göstergesi; ağ yokken anlamlı hata |
| 3 | Barkod: `mobile_scanner` + manuel barkod girişi → backend → OFF → normalize → ürün ekranı (kaynak + veri yeterliliği rozetleri) | Bilinen/bilinmeyen/içeriksiz barkod senaryoları; backend birim testleri |
| 4 | Supabase: şema migrasyonları, RLS, Auth (giriş/kayıt), açık rıza, profil kısıtlamaları | Giriş/çıkış; başka kullanıcının verisine erişilemediği testi |
| 5 | **Kural motoru** + tohum sözlüğü (14 alerjen, eşanlamlılar, E-kodları) + `POST /v1/analyses` (barkod ve manuel) | Kapsamlı `pytest` senaryoları (İ/ı, “hindistan cevizi sütü”, iz ifadeleri, bilinmeyen içerik → `UNCERTAIN`) |
| 6 | OCR: kamera/galeri → ML Kit → metin düzeltme ekranı → analiz | Galeriden örnek etiketlerle emülatör testi; gerçek cihazda kamera testi |
| 7 | Gemini: yapılandırılmış çıktı, şema + dayanak doğrulama, önbellek, deterministik moda dönüş | Bozuk/uydurma JSON simülasyon testleri; Gemini kapalıyken analiz çalışıyor |
| 8 | Analiz geçmişi (liste, detay, silme) | Sayfalama, silme, boş geçmiş |
| 9 | Alternatif ürünler + tohum betiği + besin karşılaştırması | Birim karışmaması testi; yetersiz veride öneri yok |
| 10 | Güvenlik ve test turu: yetki testleri, hata senaryoları, widget testleri, hesap silme, README, demo verisi; isteğe bağlı bulut dağıtımı | Kontrol listesi tamam |

---

## Sonuç: Net Cevap

> [!IMPORTANT]
> **Bu mimari, bir üniversite dönem projesi için uygulanabilir, sürdürülebilir ve Android Studio'da geliştirilebilir mi?**
> **Evet – ama önerilen hâliyle değil, sadeleştirilmiş hâliyle.** Teknoloji seçimleri (Flutter, ML Kit, FastAPI, Supabase, Gemini, OFF) doğru; sorun parçaların kendisinde değil, **sınırlarının belirsiz olmasında**. Görüntü yükleme, Flutter'dan doğrudan veritabanı/OFF erişimi, Supabase'in Auth dışındaki servisleri, alternatif ilişki tablosu ve ağır katmanlı mimariler çıkarıldığında, sistem **tek bir Flutter uygulaması + tek bir FastAPI servisi + Supabase (Auth + Postgres)** hâline gelir. Bu yapı bir kişinin bir dönemde yönetebileceği büyüklüktedir. Flutter projesi Android Studio'da açılıp emülatörde çalışır; backend yerelde çalıştırılıp emülatörden `10.0.2.2` ile erişilir.
>
> **Daha basit bir mimariyle aynı işlevleri gerçekleştirebilir miyiz?**
> **Seçilen “tek kapı” mimari zaten aynı işlevleri sağlayan en basit hâldir.** Bundan daha basit seçenekler (backend'siz Firebase AI Logic veya yalnızca Supabase Edge Functions) teknik olarak mümkündür ama ya kuralları ve AI doğrulamasını istemciye taşır ya da ikinci bir dil/çalışma ortamı ekler. Bu da projenin iki önceliğini (güvenilir veri, güvenilir analiz) zayıflatır ya da öğrenme yükünü artırır.

---

## Onayını Beklediğim Kararlar

1. **Profil verisinin saklandığı yer:** Önerim → Supabase'de (açık rıza + RLS + silme hakkı). Alternatif: profil ve geçmiş yalnızca cihazda tutulur (gizlilik en yüksek, ama hesap/çoklu cihaz yok ve dersin “kullanıcı yönetimi” beklentisi zayıflar).
2. **Backend dili:** Python/FastAPI (önerim) mi, yoksa backend'siz/TypeScript seçenekleri mi?
3. **State yönetimi:** `provider` + `ChangeNotifier` (önerim; Flutter resmi rehberiyle uyumlu, en az “sihir”) mi, Riverpod mu?
4. **Alternatif sistemi için demo kategorileri:** ör. bisküvi, çikolata, süt ürünleri, ekmek – uygun mu?
5. **Revize yol haritası sırası** uygun mu?
