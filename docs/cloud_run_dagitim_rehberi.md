# FoodWise — Google Cloud Run Canlı HTTPS Dağıtım Rehberi (Faz 3)

Bu rehber, FoodWise FastAPI backend'ini Apple App Transport Security (ATS) kuralına tam uyumlu **HTTPS** adresiyle Google Cloud Run üzerine dağıtmaya yönelik adım adım kurulum ve maliyet güvenliği yönergesidir.

> **Önemli not:** `Dockerfile` ve `.dockerignore` dosyaları bilinçli olarak repo kökünde (`FoodLens/Dockerfile`) tutulur. Çünkü backend, doğrulanan sözlük ve katalog dosyalarını `database/seed/` klasöründen okur; `gcloud run deploy --source .` komutu tek seferde hem `backend/app` hem `database/seed` dosyalarını paketlerken `.dockerignore` sayesinde `mobile/`, `backend/.venv/`, `backend/.env` ve testleri tamamen hariç tutar.

---

## 1. Maliyet Güvenliği ve Always Free Kotası

`europe-west1` (Belçika) Google Cloud Run **Tier 1** bölgesidir (Türkiye'ye düşük gecikme + Always Free kotasına dâhil):

- **Aylık ücretsiz kota:** 2.000.000 istek · 180.000 vCPU-saniye · 360.000 GiB-saniye
- **Önerilen güvenlik sınırları:**
  - `--min-instances=0` → Trafik yokken sunucu 0 örneğe iner, boşta bekleme maliyeti **\$0** olur.
  - `--max-instances=3` → Beklenmedik trafik artışlarında otomatik ölçekleme üst sınırı.
  - `--memory=512Mi --cpu=1 --concurrency=80 --timeout=60`
  - **Aylık bütçe alarmı (Zorunlu öneri):** Google Cloud Console → **Billing → Budgets & alerts → Create Budget** adımından **\$5** (veya eşdeğer TL) limit ve %50 / %90 / %100 e-posta uyarısı ekleyin.

---

## 2. Ön Koşullar (Docker Desktop Gerekmez)

`gcloud run deploy --source .` komutu imajı doğrudan Google Cloud Build üzerinde derler; bilgisayarınızda Docker Desktop kurulu olması gerekmez.

1. [Google Cloud CLI (`gcloud`)](https://cloud.google.com/sdk/docs/install) aracını Windows için kurun.
2. Yeni bir PowerShell penceresi açıp oturum açın ve projenizi seçin:

```powershell
gcloud auth login
gcloud projects list
gcloud config set project PROJE_ID_BURAYA
```

3. Gerekli API'leri tek seferde etkinleştirin:

```powershell
gcloud services enable run.googleapis.com cloudbuild.googleapis.com artifactregistry.googleapis.com secretmanager.googleapis.com
```

---

## 3. Gizli Anahtarları Secret Manager'a Güvenli Biçimde Kaydetme

API anahtarlarını komut geçmişine veya Git'e yazmak yerine Google Cloud Secret Manager'da saklayın (`backend/.env` dosyanızdaki değerleri yalnızca kendi terminalinizden ekleyin):

```powershell
# Her komutu çalıştırırken gerçek anahtarı dosya veya güvenli girdi ile verin:
gcloud secrets create SUPABASE_SECRET_KEY --replication-policy="automatic"
gcloud secrets create GEMINI_API_KEY --replication-policy="automatic"
gcloud secrets create ADMIN_API_KEY --replication-policy="automatic"

# Değerleri sürüm olarak ekleme (PowerShell örneği — değerleri kendi anahtarlarınızla değiştirin):
# Read-Host "SUPABASE_SECRET_KEY" -AsSecureString yerine doğrudan geçici dosya veya stdin kullanabilirsiniz:
# "GERCEK_DEGER" | gcloud secrets versions add SUPABASE_SECRET_KEY --data-file=-
```

> **İpucu:** Cloud Run varsayılan servis hesabının bu gizli değerleri okuyabilmesi için Secret Manager Secret Accessor yetkisi gerekir (ilk dağıtımda `gcloud` yetki eksiği görürse otomatik izin eklemeyi sorar veya IAM üzerinden `roles/secretmanager.secretAccessor` verilir).

---

## 4. Tek Komutla Cloud Run'a Dağıtım

Proje kök klasöründe (`c:\Projects\FoodLens`) şu komutu çalıştırın (`PROJE_REF` ve `PUBLISHABLE_KEY` alanlarını kendi Supabase değerlerinizle güncelleyin):

```powershell
cd c:\Projects\FoodLens

gcloud run deploy foodwise-api `
  --source . `
  --region europe-west1 `
  --platform managed `
  --allow-unauthenticated `
  --min-instances 0 `
  --max-instances 3 `
  --memory 512Mi `
  --cpu 1 `
  --concurrency 80 `
  --timeout 60 `
  --set-env-vars "ENVIRONMENT=production,LOG_LEVEL=INFO,CORS_ALLOWED_ORIGINS=*,TRUST_PROXY_HEADERS=true,API_RATE_LIMIT_PER_MINUTE=60,SUPABASE_URL=https://PROJE_REF.supabase.co,SUPABASE_PUBLISHABLE_KEY=sb_publishable_BURAYA,GEMINI_ENABLED=true,GEMINI_MODEL=gemini-3.5-flash-lite,GEMINI_MAX_DAILY_REQUESTS=200" `
  --set-secrets "SUPABASE_SECRET_KEY=SUPABASE_SECRET_KEY:latest,GEMINI_API_KEY=GEMINI_API_KEY:latest,ADMIN_API_KEY=ADMIN_API_KEY:latest"
```

Dağıtım bitince Google Cloud Run size kalıcı bir HTTPS adresi verir, örneğin:
`https://foodwise-api-xxxxxxxxxx-ew.a.run.app`

---

## 5. Canlı Dağıtımı Doğrulama

Tarayıcıdan veya PowerShell'den kontrol edin:

```powershell
Invoke-RestMethod "https://foodwise-api-xxxxxxxxxx-ew.a.run.app/v1/health"
```

Beklenen yanıt:
- `status: "ok"`
- `service: "foodwise-api"`
- `environment: "production"`

Moderasyon paneliniz de doğrudan HTTPS üzerinden açılır:
- `https://foodwise-api-xxxxxxxxxx-ew.a.run.app/admin` (giriş için `ADMIN_API_KEY` ister)

---

## 6. Flutter Uygulamasını Canlı HTTPS Backend ile Çalıştırma

Yerel geliştirme akışı hiç değişmez (`flutter run` verildiğinde Android emülatörü yine `http://10.0.2.2:8000`, Web/masaüstü `http://127.0.0.1:8000` kullanır).

Canlı Cloud Run backend'ine bağlanmak için yalnızca `--dart-define=API_BASE_URL=...` bayrağını ekleyin:

```powershell
cd c:\Projects\FoodLens\mobile

# Canlı Cloud Run ile geliştirme / test çalıştırması
flutter run --dart-define=API_BASE_URL=https://foodwise-api-xxxxxxxxxx-ew.a.run.app

# Canlı Android APK derlemesi
flutter build apk --release --dart-define=API_BASE_URL=https://foodwise-api-xxxxxxxxxx-ew.a.run.app

# (Faz 5'te iOS kurulduktan sonra) Canlı iOS IPA derlemesi
flutter build ipa --release --dart-define=API_BASE_URL=https://foodwise-api-xxxxxxxxxx-ew.a.run.app
```
