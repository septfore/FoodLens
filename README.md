# FoodWise (FoodLens)

Gıda ürünlerinin içerik listelerini, kullanıcının alerji, intolerans, tıbbi
beslenme kısıtlaması (çölyak vb.) ve kişisel tercihlerine göre değerlendiren,
yapay zekâ destekli Android uygulaması. Mobil Programlama dersi dönem projesi.

> **Tıbbi Uyarı:** Bu uygulama tıbbi teşhis veya tedavi önerisi sunmaz.
> Değerlendirmeler ürün etiketi verisine dayanır; arayüzde hiçbir ürün için
> *"güvenli"* veya *"daha sağlıklı"* iddiası kullanılmaz. Tüketmeden önce ürün
> ambalajını her zaman kontrol ediniz.

---

## Mimari (Özet)

```text
Flutter (Android · Material 3)
 ├── Cihaz içi Google ML Kit: canlı barkod tarama + etiket OCR (fotoğraf sunucuya gitmez)
 └── Yerel Depolama (SharedPreferences): profil, avatar/fotoğraf, kısıtlamalar, analiz geçmişi
        │  HTTPS/HTTP (yalnızca barkod, onaylı etiket metni ve anlık kısıtlama kodları)
        ▼
FastAPI Backend ("Tek Kapı")
 ├── Deterministik Türkçe normalizasyon & kural motoru (TGK 14 ana alerjen + E-kodları)
 ├── Gemini REST istemcisi (isteğe bağlı, yalnızca etiket metni; şema + dayanak doğrulamalı)
 ├── Alternatif ürün karşılaştırma motoru (aynı kategori + aynı 100 g / 100 ml ölçü birimi)
 ├── Open Food Facts API v2 istemcisi (User-Agent, alan filtresi, önbellek, hız sınırı)
 └── Güvenlik katmanı (HTTP güvenlik başlıkları, POST hız sınırı, PostgREST filtre doğrulaması)
        │  Sunucu tarafı servis anahtarı (RLS tüm tablolarda açık)
        ▼
Supabase PostgreSQL (yalnızca ortak ürün, besin, alerjen ve kural tabloları — kişisel veri yok)
```

### Tasarım ve Dokümantasyon
- Ana mimari ve yol haritası: [docs/teknik_analiz.md](docs/teknik_analiz.md)
- Aşama 10 güvenlik, test ve teslim kontrol listesi: [docs/teslim_kontrol_listesi.md](docs/teslim_kontrol_listesi.md)
- Gelecek geliştirme notu (marka bazlı aynı ürün karşılaştırması): [docs/marka_bazli_karsilastirma_notu.md](docs/marka_bazli_karsilastirma_notu.md)

---

## Klasör Yapısı ve Tamamlanan Aşamalar (Aşama 0–10)

| Klasör | İçerik | Durum |
|---|---|---|
| `mobile/` | Flutter Android uygulaması (Android Studio'da bu klasör açılır) | Aşama 1–10 ✅ |
| `backend/` | Python + FastAPI servisi (OFF, kural motoru, Gemini, alternatifler, ürün katkısı) | Aşama 2–10 ✅ |
| `database/` | SQL migrasyonları (`001_initial_schema.sql`), alerjen/içerik sözlüğü ve demo ürün kataloğu | Aşama 4–10 ✅ |
| `docs/` | Teknik analiz, teslim kontrol listesi ve gelecek geliştirme notları | ✅ |

---

## Kurulum ve Çalıştırma (Windows PowerShell)

### 1. Geliştirme Ortamı
- Flutter (stable) `3.47+` / Dart `3.13+`
- Android Studio + Android SDK (minSdk `23`) + Emülatör
- Python `3.12+` (bu projede `3.14.0` ile doğrulandı)
- Supabase PostgreSQL projesi (isteğe bağlı olarak Gemini API anahtarı)

### 2. Veritabanı (Supabase)
1. Supabase Dashboard → **SQL Editor → New query** ekranında `database/migrations/001_initial_schema.sql` dosyasını çalıştırın.
2. `backend/.env.example` dosyasını `backend/.env` olarak kopyalayıp kendi anahtarlarınızı (`SUPABASE_URL`, `SUPABASE_SECRET_KEY`, isteğe bağlı `GEMINI_API_KEY`) yazın.
3. Demo kategorilerini (bisküvi, çikolata, süt/içecekler, ekmek) tek seferlik yükleyin:
   ```powershell
   cd backend
   .\.venv\Scripts\python -m scripts.seed_products
   ```
   *(İsteğe bağlı: sonuna `--fetch-off --per-category 5` ekleyerek hız sınırına uyarak Open Food Facts Türkiye ürünlerinden ek örnek çekebilirsiniz.)*

### 3. Backend'i Başlatma
```powershell
cd backend
python -m venv .venv
.\.venv\Scripts\pip install -r requirements.txt
.\.venv\Scripts\python -m uvicorn app.main:app --reload --host 0.0.0.0 --port 8000
```
- Sağlık kontrolü: `http://127.0.0.1:8000/v1/health`
- Swagger API dokümantasyonu: `http://127.0.0.1:8000/docs`

### 4. Mobil Uygulamayı Çalıştırma
- **Android Emülatöründe:** `mobile/` klasörünü Android Studio'da açıp **Run**'a basın (emülatör otomatik olarak `http://10.0.2.2:8000` adresine bağlanır).
- **Gerçek Android Telefonda (USB):**
  ```powershell
  adb reverse tcp:8000 tcp:8000
  cd mobile
  flutter run --dart-define=API_BASE_URL=http://127.0.0.1:8000
  ```

---

## Test ve Statik Analiz Komutları

```powershell
# Backend birim, kural motoru, Gemini simülasyon, alternatif ve güvenlik testleri
cd backend
.\.venv\Scripts\python -m pytest -v

# Flutter statik analiz ve birim/widget testleri
cd mobile
dart analyze
flutter test
```

---

## İsteğe Bağlı Bulut Dağıtımı (Üretim Notları)

Backend tek bir FastAPI servisi olduğu için Render, Railway veya Google Cloud Run üzerine doğrudan dağıtılabilir:
- Başlatma komutu: `uvicorn app.main:app --host 0.0.0.0 --port $PORT`
- Ortam değişkenleri: `SUPABASE_URL`, `SUPABASE_SECRET_KEY`, `GEMINI_ENABLED`, `GEMINI_API_KEY`, `GEMINI_MODEL=gemini-3.5-flash-lite`, `CORS_ALLOWED_ORIGINS` (yalnızca izinli kaynaklar).
- Yayın (`release`) APK/AAB derlemesinde cleartext HTTP kapalıdır; mobil uygulama `--dart-define=API_BASE_URL=https://api.alanadiniz.com` ile yalnızca HTTPS üzerinden bağlanır.

---

## Gizlilik, KVKK ve Test Verisi Bildirimi

- **Gizlilik öncelikli (privacy-by-design) yaklaşım:** Kullanıcının profil adı, avatarı/profil fotoğrafı, beslenme kısıtlamaları ve analiz geçmişi **yalnızca kendi cihazında** yerel olarak saklanır; bulutta kullanıcı hesabı açılmaz ve kişisel sağlık bilgisi veritabanında tutulmaz.
- **Yapay zekâ gizliliği:** Gemini API'sine yalnızca ürün etiket metni ve ortak sözlük anahtarları gönderilir; kullanıcının kısıtlamaları veya profil bilgisi **asla** gönderilmez.
- **Silme hakkı:** Profil ekranındaki *"Profili Sıfırla ve Yeniden Kur"* düğmesi cihazdaki tüm profil, fotoğraf, kısıtlama ve analiz geçmişi verilerini tek seferde kalıcı olarak siler.
- **Ders projesi bildirimi:** Bu proje üniversite dönem projesi kapsamında **test/demo verileriyle** geliştirilmiştir. Gerçek son kullanıcıya açılmadan önce Supabase/Gemini yurt dışına veri aktarımı ve KVKK aydınlatma süreçleri ayrıca hukuki olarak değerlendirilmelidir.
- **Gizli anahtarlar:** `.env` dosyası `.gitignore` ile korunur; hiçbir API anahtarı koda yazılmaz veya Git geçmişine alınmaz.

---

## Veri Kaynağı ve Lisans Atfı

Ürün verileri [Open Food Facts](https://world.openfoodfacts.org) katkıcılarına
aittir ve [Open Database License (ODbL)](https://opendatacommons.org/licenses/odbl/1-0/)
ile lisanslanmıştır. Ürün görselleri CC BY-SA lisanslıdır.
