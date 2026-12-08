# FoodWise (geçici ad)

Gıda ürünlerinin içerik listelerini, kullanıcının beslenme kısıtlamalarına göre
değerlendirmeye yardımcı olan yapay zekâ destekli Android uygulaması.
Mobil Programlama dersi dönem projesi.

> **Uyarı:** Bu uygulama tıbbi teşhis veya tedavi önerisi sunmaz. Sonuçlar
> etiket verisine dayanır; ürün ambalajı her zaman kontrol edilmelidir.

## Mimari (özet)

```
Flutter (ML Kit: barkod + OCR + yerel profil cihazda)
   │  HTTPS (yalnızca barkod / metin / anlık kısıtlama kodları)
   ▼
FastAPI backend ──► Open Food Facts API (önbellekli)
   │           └──► Gemini API (yalnızca etiket metni, isteğe bağlı)
   ▼
Supabase PostgreSQL (ortak ürün, besin ve kural tabloları, RLS açık)
```

Ayrıntılı tasarım: [docs/teknik_analiz.md](docs/teknik_analiz.md)

## Klasör yapısı

| Klasör | İçerik | Durum |
|---|---|---|
| `mobile/` | Flutter uygulaması (Android Studio'da bu klasör açılır) | Aşama 1–9 ✅ |
| `backend/` | Python + FastAPI servisi (OFF + kural motoru + Gemini + alternatifler) | Aşama 2–9 ✅ |
| `database/` | SQL migrasyonları ve tohum verileri (alerjenler, eşanlamlılar, demo ürünler) | Aşama 4–9 ✅ |
| `docs/` | Tasarım belgeleri | ✅ |

## Geliştirme ortamı gereksinimleri

| Araç | Sürüm (bu makinede doğrulanan) |
|---|---|
| Flutter (stable) | 3.47.7 |
| Dart | 3.13.5 |
| Android Studio + Android SDK | SDK 36 / platform android-37 |
| Android emülatörü | `Medium_Phone_API_37.0` |
| Python | 3.14.0 |
| Git | 2.51 |

## Gizli bilgiler

API anahtarları (Gemini, Supabase servis anahtarı vb.) **asla** koda yazılmaz ve
Git'e gönderilmez. Her alt projede yalnızca `.env.example` şablonu bulunur;
gerçek değerler yerel `.env` dosyasına yazılır.

## Veri kaynağı ve atıf

Ürün verileri [Open Food Facts](https://world.openfoodfacts.org) katkıcılarına
aittir ve [Open Database License (ODbL)](https://opendatacommons.org/licenses/odbl/1-0/)
ile lisanslanmıştır. Ürün görselleri CC BY-SA lisanslıdır.

## Kişisel veri

Gizlilik öncelikli (privacy-by-design) yaklaşım gereği kullanıcının profili
(isim, avatar, alerjenler, hastalık kısıtlamaları) **yalnızca kendi cihazında**
yerel olarak saklanır; bulutta kullanıcı hesabı açılmaz ve kişisel sağlık
bilgisi veritabanında tutulmaz. Kullanıcı dilediği zaman profilini sıfırlayarak
tüm yerel verilerini silebilir.
