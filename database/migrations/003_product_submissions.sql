-- ============================================================================
-- FoodWise — Migrasyon 003: Eksik Ürün Moderasyon Kuyruğu
-- ============================================================================
-- Amaç (Güvenlik & Veri Bütünlüğü):
--   • Kullanıcıların eklediği eksik ürün / besin önerileri doğrudan canlı
--     `public.products` tablosuna `curated` olarak YAZILMAZ.
--   • Önce `public.product_submissions` tablosuna `status = 'pending'` olarak
--     kaydedilir; deterministik makro/sözlük ön-kontrolü ve isteğe bağlı Gemini
--     ön-kontrolü raporu `ai_precheck_json` alanında tutulur.
--   • Yalnızca yönetici onayı (`approve`) sonrasında `public.products` ve
--     `public.nutrition_facts` tablolarına `curated` olarak aktarılır.
--
-- Kurulum: Supabase Dashboard → SQL Editor → New query içine yapıştırıp Run deyin.
-- Betik idempotenttir; tekrar çalıştırılması mevcut tablolara zarar vermez.
-- ============================================================================

CREATE TABLE IF NOT EXISTS public.product_submissions (
    id uuid PRIMARY KEY DEFAULT gen_random_uuid(),
    barcode text NOT NULL,
    status text NOT NULL DEFAULT 'pending'
        CHECK (status IN ('pending', 'approved', 'rejected')),
    payload_json jsonb NOT NULL,
    ai_precheck_json jsonb NOT NULL DEFAULT '{}'::jsonb,
    reviewer_note text,
    submitted_at timestamptz NOT NULL DEFAULT now(),
    reviewed_at timestamptz
);

CREATE INDEX IF NOT EXISTS idx_product_submissions_status_submitted
    ON public.product_submissions (status, submitted_at DESC);

CREATE INDEX IF NOT EXISTS idx_product_submissions_barcode
    ON public.product_submissions (barcode);

-- Row Level Security: İstemci rolleri doğrudan okuyamaz/yazamaz; yalnızca FastAPI backend erişir.
ALTER TABLE public.product_submissions ENABLE ROW LEVEL SECURITY;
