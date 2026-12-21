# Marka Bazlı Aynı Ürün Karşılaştırması — Mimari Analiz ve Gelecek Geliştirme Notu

> [!NOTE]
> **Durum:** Altyapı ve arayüz uygulandı (2026-12-21). Kalan kullanıcı adımı: Supabase SQL Editor'de `002_product_groups.sql` migrasyonunu çalıştırmak ve `curated_brand_products.csv` şablonuna (veya uygulama içi formdan) kendi market ürünlerini eklemek.
> **Hedef:** Aynı ürün tipindeki ve paket boyutundaki farklı markaları (ör. *200 ml Sade Süt* için Marka A vs Marka B vs Marka C) hem **besin değerleri** hem de **içerik/katkı maddesi farkları ("şunda yağ daha az, bunda şu katkı yok")** açısından yan yana karşılaştırmak.

---

## 1. Mevcut Aşama 9 ile Farkı

| Özellik | Mevcut Aşama 9 (Genel Kategori) | Planlanan Geliştirme (Marka Bazlı Aynı Ürün) |
|---|---|---|
| Eşleştirme anahtarı | Geniş `category_tag` (`en:dairy`, `en:biscuits`) | Özel **`product_group_key`** (`milk_plain_200ml`, `milk_cocoa_200ml`, `biscuit_cocoa_classic`) |
| Karşılaştırılan ürünler | Aynı kategorideki farklı alt türler (ör. süt vs kefir vs pirinç içeceği) | **Aynı ürün tipinin farklı markaları** (ör. Sütaş / Pınar / İçim / Torku 200 ml sade süt) |
| Paket boyu / ölçü | Yalnızca `100 g` veya `100 ml` | `100 g / 100 ml` + isteğe bağlı **1 paket (ör. 200 ml kutu)** karşılaştırması |
| Fark gösterimi | Yalnızca sayısal besin farkı (`şeker -14 g`) | **Besin farkı + Deterministik içerik/katkı farkı** (*"Palm yağı yok"*, *"E471 yok"*, *"İlave şeker yok"*, *"2 katkı maddesi daha az"*) |
| Veri kaynağı | OFF + 15 demo ürünü | **Kullanıcının oluşturduğu doğrulanmış marka veri seti** (CSV/Excel toplu yükleme + uygulama içi form) |

---

## 2. Veritabanı Mimarisine Nasıl Eklenir?

Mevcut [001_initial_schema.sql](file:///c:/Projects/FoodLens/database/migrations/001_initial_schema.sql) şemasını bozmadan yalnızca **1 küçük tablo + 1 sütun** (`002_product_groups.sql`) eklemek yeterlidir:

```sql
-- 1. Marka bazlı birebir ürün karşılaştırma grupları
CREATE TABLE IF NOT EXISTS public.product_groups (
    key text PRIMARY KEY,                 -- ör: 'milk_plain_200ml', 'milk_cocoa_200ml', 'biscuit_cocoa_classic'
    name_tr text NOT NULL,                -- ör: '200 ml Sade Süt'
    parent_category_tag text NOT NULL,    -- ör: 'en:dairy' (genel kategoriye bağlanır)
    expected_unit text NOT NULL CHECK (expected_unit IN ('g', 'ml')),
    target_pack_value numeric,            -- ör: 200 (200 ml kutular için referans)
    pack_tolerance_pct numeric DEFAULT 25 -- ör: ±%25 (180–250 ml aralığı)
);

-- 2. Mevcut products tablosuna grup bağı (nullable → eski veriler bozulmaz)
ALTER TABLE public.products
    ADD COLUMN IF NOT EXISTS product_group_key text
        REFERENCES public.product_groups(key) ON DELETE SET NULL;

CREATE INDEX IF NOT EXISTS idx_products_group_key
    ON public.products (product_group_key);

ALTER TABLE public.product_groups ENABLE ROW LEVEL SECURITY;
```

### İki Katmanlı Eşleştirme (Fallback'li Çalışma)
1. **Öncelik 1 (Marka Bazlı Grup):** Hedef ürünün `product_group_key`'i varsa (`milk_plain_200ml`), öncelikle **yalnızca aynı `product_group_key` içindeki farklı markalar** getirilir.
2. **Öncelik 2 (Genel Kategori Yedeği):** Ürünün `product_group_key`'i yoksa (ör. OFF'tan yeni taranmış bir ürün), mevcut Aşama 9'daki `category_tag` karşılaştırması devreye girer.

---

## 3. "Şunda Şu Yok / Bunda Bu Var" — Deterministik İçerik Farkı Motoru (`ingredient_diff`)

Yapay zekâya serbest yorum yaptırmadan, mevcut doğrulanmış sözlüğümüz (`database/seed/ingredients.csv` + `rule_engine.py`) üzerinden **%100 deterministik küme farkı** hesaplanabilir:

1. Hedef ürün (`A`) ve aday marka (`B`) kural motorundan geçirilir → her ikisinin `canonical_key` kümeleri (`keys_A`, `keys_B`) ve E-kod kümeleri (`e_codes_A`, `e_codes_B`) çıkarılır.
2. **Adayda OLMAYIP hedefte OLANLAR (`keys_A - keys_B`) — öne çıkarılan "Yok" rozetleri:**
   - **Özel kontrol listesi (öncelikli etiketler):**
     - `palm_oil` → `"Palm yağı yok"`
     - `glucose_fructose_syrup` → `"Glikoz-fruktoz şurubu yok"`
     - `sugar` → `"İlave şeker yok"`
     - `aspartame`, `acesulfame_k`, `sucralose` → `"Yapay tatlandırıcı yok"`
     - `natural_flavoring` → `"Aroma verici yok"`
     - Koruyucular (`E202`, `E211`, `E220–E228`) → `"Koruyucu katkı yok"`
     - Kıvam artırıcılar / emülgatörler (`E407`, `E412`, `E415`, `E471`, `E476`) → `"Kıvam artırıcı / emülgatör (E407 vb.) yok"`
     - Renklendiriciler (`E120`, `E150d`) → `"Renklendirici yok"`
   - **Sayısal katkı farkı:** `additive_count_diff = len(e_codes_B) - len(e_codes_A)` (ör. `"2 katkı maddesi daha az"`).
3. **Adayda EKSTRA OLANLAR (`keys_B - keys_A`) — şeffaflık için:**
   - Tek taraflı övgü yapmamak için aday markada olup hedefte olmayan dikkate değer bileşenler de gösterilir (ör. `"Hurma ezmesi içerir"` veya `"Guar gam (E412) içerir"`).
4. **Besin farkı (iki ölçü seçeneği):**
   - Varsayılan: `per_100ml` veya `per_100g` (birimler asla karıştırılmaz).
   - Grup `target_pack_value` (ör. `200 ml`) tanımlıysa ve iki ürün de `200 ml` ise: arayüzde tek dokunuşla **`100 ml` ↔ `1 kutu (200 ml)`** geçişi (`değer × 2`) yapılabilir.

### Örnek API Yanıt Parçası (Taslak)

```json
{
  "comparison_mode": "brand_group",
  "product_group": {
    "key": "milk_plain_200ml",
    "name_tr": "200 ml Sade Süt",
    "target_pack": "200 ml"
  },
  "target": {
    "brand": "Marka A",
    "name": "Tam Yağlı Süt 200 ml",
    "nutrition_per_100ml": { "energy_kcal": 61, "fat_g": 3.3, "saturated_fat_g": 2.1, "protein_g": 3.1 }
  },
  "comparisons": [
    {
      "brand": "Marka B",
      "name": "Yarım Yağlı Süt 200 ml",
      "status_for_user": "NO_CONFLICT_FOUND",
      "nutrition_diff": { "energy_kcal": -15.0, "fat_g": -1.8, "saturated_fat_g": -1.1, "protein_g": 0.1 },
      "ingredient_diff": {
        "absent_in_candidate_tr": ["İlave şeker yok", "Kıvam artırıcı (E407) yok"],
        "extra_in_candidate_tr": [],
        "additive_count_target": 1,
        "additive_count_candidate": 0
      },
      "highlights_tr": ["Yağ 1.8 g daha az", "Enerji 15 kcal daha az", "Katkı maddesi yok"]
    }
  ]
}
```

---

## 4. Kendi Veri Setini Oluşturma Altyapısı (En Pratik İş Akışı)

Türkiye'deki gerçek market ürünlerini (ör. 4–5 ürün grubunda 4–6'şar marka = ~25–30 gerçek ürün) Open Food Facts'ten otomatik çekmek eksik ve tutarsız olacağı için **senin oluşturacağın küratörlü veri seti** en güvenilir çözümdür. İki paralel giriş yolu planlanır:

### Yol 1 — Excel / Google Sheets → CSV Şablonu → Tek Komutla Yükleme (Toplu Veri İçin En Hızlı)
`database/seed/curated_brand_products.csv` şablonu:

| Sütun | Örnek | Açıklama |
|---|---|---|
| `product_group_key` | `milk_plain_200ml` | Karşılaştırılacak marka grubu anahtarı |
| `group_name_tr` | `200 ml Sade Süt` | Ekranda görünen grup başlığı |
| `parent_category_tag` | `en:dairy` | Üst kategori (`en:dairy`, `en:biscuits`, `en:chocolates`, `en:breads`) |
| `brand` | `Marka A` | Marka adı |
| `name` | `Tam Yağlı UHT Süt 200 ml` | Ürün adı |
| `barcode` | `869...` | Ambalajdaki gerçek EAN-13 barkod |
| `quantity_value` | `200` | Net miktar sayısı |
| `quantity_unit` | `ml` | `g` veya `ml` |
| `ingredients_text` | `Pastörize inek sütü.` | Ambalajdaki tam içindekiler metni |
| `energy_kcal` … `salt_g` | `61`, `3.3`, `2.1`, … | `100 ml` veya `100 g` başına besin değerleri |

- **Doğrulayıcı + Yükleyici betik (`seed_products.py --brand-csv`):**
  - Yüklemeden önce tutarlılık denetimi yapar (ör. `saturated_fat_g > fat_g` veya `sugars_g > carbohydrates_g` ise uyarır; kural motorunun tanımadığı içerik kelimelerini raporlar ki sözlüğe ekleyebilesin!).
  - Tüm grupları ve ürünleri tek seferde Supabase'e `upsert` eder.

### Yol 2 — Uygulama İçi Ürün Ekleme Ekranı ([contribute_product_screen.dart](file:///c:/Projects/FoodLens/mobile/lib/features/product/contribute_product_screen.dart))
- Mevcut **"Eksik Ürün / Besin Ekle"** ekranına **`Ürün Grubu` seçici** (`200 ml Sade Süt`, `200 ml Kakaolu Süt`, `+ Yeni Grup Ekle`) eklenir.
- İsteğe bağlı olarak içindekiler metni alanına **cihaz içi OCR ("Etiketten Oku")** butonu eklenerek elle yazma zahmeti azaltılır.

---

## 5. Mobil Arayüz (UX) Tasarım Planı

1. **Karşılaştırma Modu Seçimi (Sekmeli veya Otomatik):**
   - Ürün bir marka grubuna aitse varsayılan olarak **"Aynı Ürün — Marka Karşılaştırması (200 ml Sade Süt)"** açılır; isterse üstten **"Genel Kategori"** görünümüne geçebilir.
2. **Öncelik Sıralama Çipleri:**
   - Kullanıcı karşılaştırmayı neye göre sıralamak istediğini seçebilir:
     - `En az yağ` · `En az şeker` · `En yüksek protein` · `En az tuz` · `En az katkı maddesi` · `Nutri-Score`
3. **Marka Kartı + Yan Yana Tablo ("2 Markayı Karşılaştır"):**
   - Her marka kartında üstte **3'e kadar özet fark rozeti** (*"Yağ -1.8 g"*, *"İlave şeker yok"*, *"0 katkı maddesi"*).
   - İki markayı seçince **yan yana tablo**: Marka A vs Marka B (besin satırları + *"A'da olup B'de olmayanlar"* / *"B'de olup A'da olmayanlar"* + alerjen/kısıtlama durumu).
4. **Tarafsızlık ve Güvenlik Kuralı:**
   - Hiçbir marka için *"en sağlıklı"* veya *"kesin güvenli"* ifadesi kullanılmaz; yalnızca etiket verisinden türetilen ölçülebilir farklar gösterilir.

---

## 6. Uygulamaya Geçerken Yapılacaklar Kontrol Listesi

- [x] `database/migrations/002_product_groups.sql` oluşturuldu *(Supabase SQL Editor'de çalıştırılacak)*.
- [x] `database/seed/curated_brand_products.csv` dosyası Open Food Facts Türkiye'den çekilen **6 ürün grubunda 27 gerçek barkodlu ürünle** (Pınar, Dost, İçim, Sütaş, Birşah, Sek, Ülker, Eti, Tarım Kredi, Godiva, Buono, Wefood) dolduruldu.
- [x] `backend/app/services/ingredient_diff.py` ile deterministik içerik/katkı farkı hesaplayıcısı yazıldı + `pytest` testleri eklendi.
- [x] `backend/app/services/alternatives.py` içine `product_group_key` öncelikli marka karşılaştırması, 1 paket ölçekleme ve kullanıcı sıralama ölçütü (`sort_by`) eklendi.
- [x] `backend/scripts/seed_products.py` içine `--brand-csv` ve `--validate-only` doğrulamalı toplu yükleme modu eklendi.
- [x] `ContributeProductScreen` içine `Marka Karşılaştırma Grubu` seçici ve cihaz içi OCR kısayolu eklendi.
- [x] `AlternativesScreen` içine marka bazlı fark rozetleri, sıralama çipleri, `100 ml/g ↔ 1 Paket` geçişi ve 2 markayı yan yana karşılaştırma görünümü eklendi.
