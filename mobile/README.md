# FoodWise Mobil Uygulaması (Flutter / Android)

Bu klasör Android Studio'da doğrudan açılabilecek Flutter projesini içerir.

## Çalıştırma (Supabase Auth ile)

Önce `dart_defines.example.json` dosyasını `dart_defines.json` olarak kopyalayıp
kendi Supabase `SUPABASE_URL` ve `SUPABASE_PUBLISHABLE_KEY` değerlerinizi yazın
(`dart_defines.json` Git'e gönderilmez).

```powershell
cd mobile
flutter pub get
flutter run --dart-define-from-file=dart_defines.json
```

Android Studio'da **Run → Edit Configurations → Additional run args** alanına
şu satırı eklerseniz her **Run (▶)** basışında otomatik yüklenir:

```text
--dart-define-from-file=dart_defines.json
```

## Statik analiz ve testler

```powershell
cd mobile
dart analyze
flutter test
```
