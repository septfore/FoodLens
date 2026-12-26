# FoodWise — Faz 4 Kurulum Rehberi (Apple ile Giriş, Haftalık Kota, RevenueCat & GitHub Pages)

Bu rehber, Faz 4 kodlarını canlı **Render** backend'iniz, **Supabase** projeniz, **RevenueCat** paneliniz ve **GitHub Pages** yasal sayfalarınızla bağlamak için gereken kısa adımları özetler.

---

## 1. Supabase Veritabanı Migrasyonu (`004_usage_and_entitlements.sql`)

1. Supabase Dashboard → **SQL Editor → New query** ekranını açın.
2. [004_usage_and_entitlements.sql](../database/migrations/004_usage_and_entitlements.sql) içeriğini yapıştırıp **Run** deyin.
3. Bu betik şu 3 tabloyu (tamamı RLS korumalı, sıfır sağlık verisi) ve atomik `increment_weekly_usage` RPC fonksiyonunu ekler:
   - `public.user_entitlements` (`user_id`, `plan`, `subscription_status`, `expires_at`, `will_renew`)
   - `public.weekly_usage` (`subject_key`, `week_key`, `vision_ocr_count`, `compare_count`, `total_smart_count`)
   - `public.revenuecat_webhook_events` (`event_id` idempotency koruması)

---

## 2. Render Ortam Değişkenleri (Environment Variables)

Render Dashboard → `foodwise-api` servisiniz → **Environment** sekmesine şu değişkenleri ekleyin:

| Değişken | Örnek / Açıklama |
|---|---|
| `QUOTA_ENFORCEMENT_ENABLED` | `true` |
| `FREE_WEEKLY_SMART_LIMIT` | `3` |
| `GUEST_WEEKLY_SMART_LIMIT` | `3` |
| `REVENUECAT_ENTITLEMENT_ID` | `pro` |
| `REVENUECAT_WEBHOOK_AUTH_HEADER` | `Bearer <uzun-rastgele-gizli-deger>` (RevenueCat webhook ayarındakiyle birebir aynı) |
| `REVENUECAT_SECRET_API_KEY` | `sk_...` (RevenueCat → Project Settings → API Keys → Secret API key; `POST /v1/me/restore` canlı eşitlemesi için) |
| `LEGAL_PRIVACY_URL` | `https://septfore.github.io/FoodLens/legal/privacy.html` |
| `LEGAL_TERMS_URL` | `https://septfore.github.io/FoodLens/legal/terms.html` |

> **Durum Notu (Yapılacak):** `REVENUECAT_ENTITLEMENT_ID`, `REVENUECAT_WEBHOOK_AUTH_HEADER` ve `REVENUECAT_SECRET_API_KEY` henüz Render Environment Variables içine **eklenmedi** — RevenueCat hesabı/paneli kurulduğunda Render'a eklenecek.

> **JWT doğrulama notu:** Backend, `SUPABASE_URL` üzerinden `{SUPABASE_URL}/auth/v1/.well-known/jwks.json` (ES256/RS256) ve `/auth/v1/user` yedek doğrulamasını otomatik yapar. Eski HS256 JWT kullanan bir projeniz varsa ayrıca `SUPABASE_JWT_SECRET` ekleyebilirsiniz.

---

## 3. Ücretsiz GitHub Pages ile Gizlilik Politikası & EULA Yayını

App Store Connect gönderiminde canlı HTTPS **Privacy Policy** ve **Terms of Use (EULA)** URL'leri zorunludur. Sayfalar hazır (`docs/index.html`, `docs/legal/privacy.html`, `docs/legal/terms.html`):

1. Faz 4 commit'ini GitHub'a `git push` edin.
2. GitHub → `septfore/FoodLens` → **Settings → Pages**:
   - **Source:** `Deploy from a branch`
   - **Branch:** `main` · **Folder:** `/docs` → **Save**
3. 1-2 dakika içinde kalıcı HTTPS bağlantılarınız yayına girer:
   - `https://septfore.github.io/FoodLens/legal/privacy.html`
   - `https://septfore.github.io/FoodLens/legal/terms.html`

---

## 4. Supabase Auth (Apple ile Giriş) & RevenueCat Webhook Bağlantısı

> **Durum Notu (Yapılacak):** Apple Developer hesabı henüz **açılmadı**; aşağıdaki Apple Sign-In, App Store Connect ve RevenueCat adımları hesap açıldıktan sonra uygulanacak.

1. **Supabase Dashboard → Authentication → Providers → Apple:**
   - Apple Developer Portal'dan alınan **Bundle ID** / **Services ID**, **Team ID**, **Key ID** ve `.p8` gizli anahtarını tanımlayın.
2. **RevenueCat Dashboard:**
   - Entitlement adı: `pro`
   - Ürün kimlikleri (App Store Connect ile aynı): `foodwise_pro_monthly`, `foodwise_pro_yearly`
   - **Integrations → Webhooks → Add Webhook:**
     - **URL:** `https://<RENDER_SERVIS_ADRESINIZ>/v1/webhooks/revenuecat`
     - **Authorization Header:** Render'da tanımladığınız `REVENUECAT_WEBHOOK_AUTH_HEADER` değerinin aynısı
     - **Test Webhook** düğmesine basın → `200 OK` (`{"ok": true, "event_type": "TEST"}`) dönmelidir.
3. **Flutter Canlı Derleme Bayrakları:**
   ```powershell
   flutter run `
     --dart-define=API_BASE_URL=https://<RENDER_SERVIS_ADRESINIZ> `
     --dart-define=SUPABASE_URL=https://<PROJE_REF>.supabase.co `
     --dart-define=SUPABASE_PUBLISHABLE_KEY=sb_publishable_... `
     --dart-define=REVENUECAT_APPLE_API_KEY=appl_...
   ```
