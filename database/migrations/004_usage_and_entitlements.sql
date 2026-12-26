-- ============================================================================
-- FoodWise — Migrasyon 004: Haftalık Kota, Abonelik Hakları ve RevenueCat
-- ============================================================================
-- Gizlilik Koruyan Hibrit Model:
--   • Kişisel sağlık verileri (alerjiler, hastalıklar, kısıtlamalar, profil
--     fotoğrafı) BU TABLOLARA ASLA YAZILMAZ; yalnızca cihazda yerel tutulur.
--   • Bu migrasyon yalnızca anonimleştirilmiş/kimlik bazlı abonelik planı
--     (`free` | `pro`), haftalık kullanım sayacı ve RevenueCat webhook
--     idempotency kayıtlarını tutar.
--   • Tüm tablolarda Row Level Security (RLS) açıktır ve istemci rollerine
--     doğrudan yazma/okuma izni verilmez; tüm işlemler FastAPI backend
--     üzerinden doğrulanmış JWT veya webhook anahtarıyla yürütülür.
--
-- Kurulum: Supabase Dashboard → SQL Editor → New query içine yapıştırıp Run deyin.
-- Betik idempotenttir; tekrar çalıştırılması mevcut verilere zarar vermez.
-- ============================================================================

-- 1. Kullanıcı Abonelik Hakları (yalnızca plan ve abonelik durumu — sağlık verisi YOK)
CREATE TABLE IF NOT EXISTS public.user_entitlements (
    user_id uuid PRIMARY KEY,
    plan text NOT NULL DEFAULT 'free'
        CHECK (plan IN ('free', 'pro')),
    subscription_status text NOT NULL DEFAULT 'none'
        CHECK (subscription_status IN (
            'none',
            'active',
            'grace_period',
            'cancelled',
            'expired',
            'billing_issue'
        )),
    store text,
    product_id text,
    entitlement_id text,
    will_renew boolean NOT NULL DEFAULT false,
    expires_at timestamptz,
    revenuecat_app_user_id text,
    last_event_at timestamptz,
    created_at timestamptz NOT NULL DEFAULT now(),
    updated_at timestamptz NOT NULL DEFAULT now()
);

CREATE INDEX IF NOT EXISTS idx_user_entitlements_plan_expires
    ON public.user_entitlements (plan, expires_at);

-- 2. Haftalık Akıllı Kullanım Sayaçları (Vision OCR + A-vs-B Karşılaştırma)
-- subject_key: 'user:<supabase_uuid>' veya 'guest:<sha256>'
-- week_key: ISO UTC hafta anahtarı, ör. '2026-W52'
CREATE TABLE IF NOT EXISTS public.weekly_usage (
    subject_key text NOT NULL,
    week_key text NOT NULL,
    vision_ocr_count integer NOT NULL DEFAULT 0 CHECK (vision_ocr_count >= 0),
    compare_count integer NOT NULL DEFAULT 0 CHECK (compare_count >= 0),
    total_smart_count integer NOT NULL DEFAULT 0 CHECK (total_smart_count >= 0),
    updated_at timestamptz NOT NULL DEFAULT now(),
    PRIMARY KEY (subject_key, week_key)
);

CREATE INDEX IF NOT EXISTS idx_weekly_usage_week_key
    ON public.weekly_usage (week_key);

-- 3. RevenueCat Webhook Idempotency Kaydı (tekrarlanan bildirimleri engeller)
CREATE TABLE IF NOT EXISTS public.revenuecat_webhook_events (
    event_id text PRIMARY KEY,
    event_type text NOT NULL,
    app_user_id text NOT NULL,
    received_at timestamptz NOT NULL DEFAULT now()
);

CREATE INDEX IF NOT EXISTS idx_revenuecat_webhook_events_received
    ON public.revenuecat_webhook_events (received_at DESC);

-- 4. Atomik Haftalık Kullanım Artırma Fonksiyonu (eşzamanlı çift dokunuş koruması)
CREATE OR REPLACE FUNCTION public.increment_weekly_usage(
    p_subject_key text,
    p_week_key text,
    p_feature text
)
RETURNS TABLE (
    vision_ocr_count integer,
    compare_count integer,
    total_smart_count integer
)
LANGUAGE plpgsql
SECURITY DEFINER
SET search_path = public
AS $$
DECLARE
    v_ocr_inc integer := CASE WHEN p_feature = 'vision_ocr' THEN 1 ELSE 0 END;
    v_cmp_inc integer := CASE WHEN p_feature = 'compare' THEN 1 ELSE 0 END;
BEGIN
    INSERT INTO public.weekly_usage (
        subject_key,
        week_key,
        vision_ocr_count,
        compare_count,
        total_smart_count,
        updated_at
    )
    VALUES (
        p_subject_key,
        p_week_key,
        v_ocr_inc,
        v_cmp_inc,
        1,
        now()
    )
    ON CONFLICT (subject_key, week_key)
    DO UPDATE SET
        vision_ocr_count = public.weekly_usage.vision_ocr_count + v_ocr_inc,
        compare_count = public.weekly_usage.compare_count + v_cmp_inc,
        total_smart_count = public.weekly_usage.total_smart_count + 1,
        updated_at = now()
    RETURNING
        public.weekly_usage.vision_ocr_count,
        public.weekly_usage.compare_count,
        public.weekly_usage.total_smart_count
    INTO vision_ocr_count, compare_count, total_smart_count;

    RETURN NEXT;
END;
$$;

REVOKE ALL ON FUNCTION public.increment_weekly_usage(text, text, text)
    FROM PUBLIC, anon, authenticated;

-- 5. Row Level Security: İstemci rolleri doğrudan okuyamaz/yazamaz; yalnızca backend erişir.
ALTER TABLE public.user_entitlements ENABLE ROW LEVEL SECURITY;
ALTER TABLE public.weekly_usage ENABLE ROW LEVEL SECURITY;
ALTER TABLE public.revenuecat_webhook_events ENABLE ROW LEVEL SECURITY;
