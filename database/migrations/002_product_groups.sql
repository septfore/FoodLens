-- ============================================================================
-- FoodWise — Migrasyon 002: Marka Bazlı Aynı Ürün Karşılaştırma Grupları
-- ============================================================================
-- Mevcut 001_initial_schema.sql tablolarını bozmadan:
--   1. `public.product_groups` tablosunu oluşturur (ör. 'milk_plain_200ml',
--      'milk_cocoa_200ml', 'biscuit_cocoa_classic', 'chocolate_dark').
--   2. `public.products` tablosuna isteğe bağlı `product_group_key` ekler.
--   3. 6 standart marka karşılaştırma grubunu tohum veri olarak yükler.
--
-- Kurulum: Supabase Dashboard → SQL Editor → New query içine yapıştırıp Run deyin.
-- Betik idempotenttir; tekrar çalıştırılması zarar vermez.
-- ============================================================================

CREATE TABLE IF NOT EXISTS public.product_groups (
    key text PRIMARY KEY,
    name_tr text NOT NULL,
    parent_category_tag text NOT NULL,
    expected_unit text NOT NULL CHECK (expected_unit IN ('g', 'ml')),
    target_pack_value numeric,
    pack_tolerance_pct numeric NOT NULL DEFAULT 25
);

ALTER TABLE public.products
    ADD COLUMN IF NOT EXISTS product_group_key text
        REFERENCES public.product_groups(key) ON DELETE SET NULL;

CREATE INDEX IF NOT EXISTS idx_products_group_key
    ON public.products (product_group_key);

ALTER TABLE public.product_groups ENABLE ROW LEVEL SECURITY;

INSERT INTO public.product_groups (key, name_tr, parent_category_tag, expected_unit, target_pack_value, pack_tolerance_pct) VALUES
    ('milk_plain_200ml',      '200 ml Sade Süt',                   'en:dairy',      'ml',  200, 25),
    ('milk_plain_1l',         '1 L Sade Süt',                      'en:dairy',      'ml', 1000, 25),
    ('milk_cocoa_200ml',      '200 ml Kakaolu Süt',                'en:dairy',      'ml',  200, 25),
    ('biscuit_cocoa_classic', 'Kakaolu Bisküvi ve Gofret',         'en:biscuits',   'g',   145, 35),
    ('chocolate_dark',        'Bitter Çikolata',                   'en:chocolates', 'g',    75, 40),
    ('cracker_bread',         'Kraker, Grissini ve Gevrek',        'en:breads',     'g',   100, 60)
ON CONFLICT (key) DO UPDATE SET
    name_tr = EXCLUDED.name_tr,
    parent_category_tag = EXCLUDED.parent_category_tag,
    expected_unit = EXCLUDED.expected_unit,
    target_pack_value = EXCLUDED.target_pack_value,
    pack_tolerance_pct = EXCLUDED.pack_tolerance_pct;
