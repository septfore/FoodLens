# FoodWise — Faz 5: iOS Kurulumu & Mac Olmadan Codemagic TestFlight Rehberi

Bu rehber, Windows üzerinde geliştirilen FoodWise projesini **Mac bilgisayar olmadan** Codemagic CI/CD ile imzalayıp gerçek iPhone üzerinde **TestFlight**'a göndermek için adım adım yönergedir.

---

## 1. Projede Hazır Yapılandırılan iOS Bileşenleri

- **Bundle ID:** `com.foodwise.foodwise` (`mobile/ios/Runner.xcodeproj/project.pbxproj`)
- **Minimum iOS Sürümü:** `iOS 15.0` (`Podfile` + `project.pbxproj`)
- **İzinler (`mobile/ios/Runner/Info.plist`):**
  - `NSCameraUsageDescription` (Barkod tarama ve etiket fotoğrafı çekimi)
  - `NSPhotoLibraryUsageDescription` / `NSPhotoLibraryAddUsageDescription` (Galeri & profil fotoğrafı)
  - `ITSAppUsesNonExemptEncryption = false` (Standart HTTPS — her TestFlight yüklemesinde şifreleme sorusunu atlar)
- **Yetkiler (`mobile/ios/Runner/Runner.entitlements`):**
  - `com.apple.developer.applesignin` (`Default`) — Debug, Profile ve Release hedeflerine bağlı.
- **Native Swift 5 Köprüleri (`mobile/ios/Runner/AppDelegate.swift`):**
  - `com.foodwise/apple_auth`: `AuthenticationServices` + `CryptoKit` ile gerçek **Sign in with Apple** (SHA-256 nonce ile Supabase Auth uyumlu).
  - `com.foodwise/revenuecat`: iOS 15+ **StoreKit 2** (`Product.products`, `product.purchase(appAccountToken:)`, `AppStore.sync()`).
- **Marka İkonu & Açılış Ekranı:**
  - Şeffaflık içermeyen (App Store uyumlu) tüm 15 iOS ikon boyutu (`20x20` → `1024x1024`), 3 `LaunchImage` boyutu ve Android `mipmap-*` ikonları üretildi.

---

## 2. Apple Developer Hesabı Olmadan İlk iOS Derleme Testi (Ücretsiz)

Codemagic ücretsiz planında (ayda 500 dakika Mac Mini M2) Apple Developer hesabınız henüz hazır olmasa bile iOS derlenebilirliğini hemen doğrulayabilirsiniz:

1. [codemagic.io](https://codemagic.io) adresinde GitHub hesabınızla oturum açın ve `septfore/FoodLens` reposunu ekleyin.
2. Repo kökündeki [codemagic.yaml](../codemagic.yaml) otomatik algılanır.
3. **`FoodWise iOS Unsigned Build Check`** iş akışını başlatın (`Start new build`).
4. Bu adım buluttaki Mac üzerinde `flutter pub get`, `dart analyze`, `flutter test`, `pod install` ve `flutter build ios --release --no-codesign` komutlarını uçtan uca doğrular.

---

## 3. Gerçek iPhone TestFlight Yayını İçin Codemagic Kurulumu

> **Durum Notu (Yapılacak):** Apple Developer Program hesabı henüz **açılmadı**. Hesap açılana kadar yalnızca Bölüm 2'deki ücretsiz `ios-unsigned-check` iş akışı çalıştırılabilir; aşağıdaki TestFlight, Sign in with Apple ve RevenueCat/App Store Connect adımları hesap açıldıktan sonra tamamlanacak.

Apple Developer Program (\$99/yıl) aktif olduğunda:

### Adım A — App Store Connect'te Uygulama ve Ürünler
1. **App Store Connect → Apps → New App:**
   - Platform: `iOS` · Name: `FoodWise` · Bundle ID: `com.foodwise.foodwise` · SKU: `foodwise-ios`
   - Uygulamanın **App Information → Apple ID** (sayısal kimlik) değerini not alın.
2. **Apple Developer Portal → Identifiers → `com.foodwise.foodwise`:**
   - **Sign in with Apple** ve **In-App Purchase** yetkilerinin işaretli olduğundan emin olun.
3. **App Store Connect → Subscriptions:**
   - Abonelik grubu: `FoodWise Pro`
   - Ürün kimlikleri: `foodwise_pro_monthly` ve `foodwise_pro_yearly`
4. **App Store Connect → Users and Access → Integrations → App Store Connect API:**
   - Role: `App Manager` ile yeni bir API anahtarı oluşturup `.p8` dosyasını, `Issuer ID` ve `Key ID` bilgilerini indirin.

### Adım B — Codemagic Bağlantısı ve Ortam Değişkenleri
1. Codemagic → **Teams → Integrations → App Store Connect**:
   - Name: **`FoodWiseAppStoreConnect`** (`codemagic.yaml` ile birebir aynı!)
   - `.p8`, `Issuer ID` ve `Key ID` bilgilerini kaydedin.
2. Codemagic → Uygulamanız → **Environment variables** altında **`foodwise_prod`** grubunu oluşturup şu değişkenleri ekleyin (gizli olanları *Secure* işaretleyin):
   - `APP_STORE_APPLE_ID` → App Store Connect'teki sayısal Apple ID
   - `API_BASE_URL` → Canlı Render HTTPS adresiniz (ör. `https://foodwise-api-xxxx.onrender.com`)
   - `SUPABASE_URL` → `https://<PROJE_REF>.supabase.co`
   - `SUPABASE_PUBLISHABLE_KEY` → `sb_publishable_...`
   - `REVENUECAT_APPLE_API_KEY` → (isteğe bağlı, RevenueCat SDK eklenirse `appl_...`)
3. **`FoodWise iOS TestFlight Release`** iş akışını çalıştırın → derleme tamamlandığında IPA otomatik olarak **TestFlight**'a yüklenir!
