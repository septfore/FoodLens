# FoodWise Veritabanı Migrasyonları (Supabase / PostgreSQL)

## Migrasyonu Supabase'e uygulama

1. Supabase Dashboard'da **`foodlens`** projesini açın.
2. Sol menüden **SQL Editor → New query** seçin.
3. `migrations/001_initial_schema.sql` dosyasının tüm içeriğini yapıştırıp **Run** düğmesine basın.

Betik idempotenttir (`IF NOT EXISTS`, `ON CONFLICT DO NOTHING`), tekrar çalıştırılması zarar vermez.

## Güvenlik (RLS)

Tüm tablolarda `ENABLE ROW LEVEL SECURITY` aktiftir ve istemci rolleri (`anon`, `authenticated`) için erişim politikası yoktur. Mobil uygulama tablolara doğrudan erişemez; tüm veri işlemleri FastAPI backend üzerinden doğrulanmış JWT ile yürütülür.
