# FoodWise Veritabanı Migrasyonları (Supabase / PostgreSQL)

## Mimari model (Gizlilik Öncelikli)

- **Kullanıcı profili, alerjiler, hastalık kısıtlamaları ve geçmiş analizler** yalnızca kullanıcının cihazında yerel olarak saklanır; sunucuya kişisel sağlık verisi kaydedilmez.
- **Supabase PostgreSQL** yalnızca herkese ortak ürün önbelleği (`products`), besin değerleri (`nutrition_facts`), kısıtlama kataloğu (`restrictions`) ve doğrulanmış içerik/kural sözlüğü (`ingredients`, `ingredient_rules`) için kullanılır.

## Migrasyonu Supabase'e uygulama

1. Supabase Dashboard'da **`foodlens`** projesini açın.
2. Sol menüden **SQL Editor → New query** seçin.
3. `migrations/001_initial_schema.sql` dosyasının içeriğini yapıştırıp **Run** düğmesine basın.

Betik idempotenttir (`IF NOT EXISTS`, `ON CONFLICT DO NOTHING`), tekrar çalıştırılması zarar vermez.

## Güvenlik (RLS)

Tüm tablolarda `ENABLE ROW LEVEL SECURITY` aktiftir ve istemci rolleri için doğrudan erişim politikası yoktur. Mobil uygulama Supabase'e doğrudan bağlanmaz; yalnızca FastAPI backend ortak ürün/kural verilerine erişir.
