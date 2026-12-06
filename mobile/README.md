# FoodWise Mobil Uygulaması (Flutter / Android)

Bu klasör Android Studio'da doğrudan açılabilecek Flutter projesini içerir.

Kullanıcı profili (isim, avatar, alerjenler, hastalık/intolerans kısıtlamaları)
**yalnızca bu cihazda yerel olarak** (`SharedPreferences`) saklanır; hesap açma
veya ekstra yapılandırma dosyası gerekmez.

## Çalıştırma

```powershell
cd mobile
flutter pub get
flutter run
```

## Statik analiz ve testler

```powershell
cd mobile
dart analyze
flutter test
```
