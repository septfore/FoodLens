-- ============================================================================
-- FoodWise — Ortak Ürün, Besin ve Kural Veritabanı Şeması (Supabase PostgreSQL)
-- ============================================================================
-- Mimari karar (Seçenek B — Gizlilik Öncelikli):
--   • Kullanıcı profili, alerji/hastalık kısıtlamaları ve analiz geçmişi
--     yalnızca kullanıcının kendi cihazında yerel olarak saklanır.
--   • Supabase PostgreSQL yalnızca herkese ortak, kişisel veri içermeyen
--     ürün önbelleği, besin değerleri, alerjen kataloğu ve içerik kurallarını
--     barındırır.
--   • Tüm tablolarda Row Level Security (RLS) AÇIKTIR ve istemci rolleri için
--     doğrudan erişim politikası yoktur; erişim yalnızca FastAPI backend
--     üzerinden gerçekleşir ("tek kapı").
--
-- Kurulum: Supabase Dashboard → SQL Editor → New query içine yapıştırıp Run deyin.
-- ============================================================================

CREATE EXTENSION IF NOT EXISTS pgcrypto;

-- 1. Standart kısıtlama kataloğu (Türk Gıda Kodeksi 14 ana alerjen + yaygın kısıtlamalar)
CREATE TABLE IF NOT EXISTS public.restrictions (
    code text PRIMARY KEY,
    name_tr text NOT NULL,
    group_type text NOT NULL CHECK (group_type IN ('allergen', 'substance', 'diet')),
    default_kind text NOT NULL CHECK (default_kind IN ('allergy', 'intolerance', 'medical', 'preference')),
    is_major_allergen boolean NOT NULL DEFAULT false
);

-- 2. Doğrulanmış içerik sözlüğü (Aşama 5 tohum verileriyle doldurulacak)
CREATE TABLE IF NOT EXISTS public.ingredients (
    id serial PRIMARY KEY,
    canonical_key text NOT NULL UNIQUE,
    name_tr text NOT NULL,
    e_number text,
    function_category text,
    explanation_tr text,
    source_ref text,
    reviewed boolean NOT NULL DEFAULT false
);

CREATE TABLE IF NOT EXISTS public.ingredient_aliases (
    id serial PRIMARY KEY,
    ingredient_id int NOT NULL REFERENCES public.ingredients(id) ON DELETE CASCADE,
    alias_normalized text NOT NULL UNIQUE,
    lang text NOT NULL DEFAULT 'tr' CHECK (lang IN ('tr', 'en'))
);

CREATE INDEX IF NOT EXISTS idx_ingredient_aliases_ingredient_id
    ON public.ingredient_aliases (ingredient_id);

-- 3. İçerik → kısıtlama deterministik kuralları
CREATE TABLE IF NOT EXISTS public.ingredient_rules (
    id serial PRIMARY KEY,
    ingredient_id int NOT NULL REFERENCES public.ingredients(id) ON DELETE CASCADE,
    restriction_code text NOT NULL REFERENCES public.restrictions(code) ON DELETE CASCADE,
    relation text NOT NULL CHECK (relation IN ('contains', 'possible')),
    note_tr text,
    source_ref text,
    UNIQUE (ingredient_id, restriction_code)
);

-- 4. Ortak ürünler (Open Food Facts önbelleği ve küratörlü ürünler)
CREATE TABLE IF NOT EXISTS public.products (
    id uuid PRIMARY KEY DEFAULT gen_random_uuid(),
    barcode text NOT NULL UNIQUE,
    name text NOT NULL,
    brand text,
    category_tag text,
    quantity_value numeric,
    quantity_unit text CHECK (quantity_unit IS NULL OR quantity_unit IN ('g', 'ml')),
    ingredients_text text,
    ingredients_lang text,
    nutriscore_grade text,
    nova_group int CHECK (nova_group IS NULL OR (nova_group BETWEEN 1 AND 4)),
    source text NOT NULL CHECK (source IN ('off', 'curated')),
    ingredient_data_quality text NOT NULL CHECK (ingredient_data_quality IN ('sufficient', 'partial', 'insufficient')),
    nutrition_data_quality text NOT NULL CHECK (nutrition_data_quality IN ('sufficient', 'partial', 'insufficient')),
    verification text NOT NULL CHECK (verification IN ('unverified', 'curated')),
    source_meta jsonb NOT NULL DEFAULT '{}'::jsonb,
    fetched_at timestamptz NOT NULL DEFAULT now()
);

CREATE INDEX IF NOT EXISTS idx_products_category_tag
    ON public.products (category_tag);

-- 5. Ayrıştırılmış ürün içerikleri
CREATE TABLE IF NOT EXISTS public.product_ingredients (
    id uuid PRIMARY KEY DEFAULT gen_random_uuid(),
    product_id uuid NOT NULL REFERENCES public.products(id) ON DELETE CASCADE,
    ingredient_id int REFERENCES public.ingredients(id) ON DELETE SET NULL,
    raw_text text NOT NULL,
    position int NOT NULL,
    parent_position int,
    percent numeric,
    match_method text NOT NULL CHECK (match_method IN ('alias', 'off_taxonomy', 'ai', 'none'))
);

CREATE INDEX IF NOT EXISTS idx_product_ingredients_product_id
    ON public.product_ingredients (product_id);

-- 6. Besin değerleri (100 g / 100 ml / porsiyon ayrı satırlar)
CREATE TABLE IF NOT EXISTS public.nutrition_facts (
    id uuid PRIMARY KEY DEFAULT gen_random_uuid(),
    product_id uuid NOT NULL REFERENCES public.products(id) ON DELETE CASCADE,
    basis text NOT NULL CHECK (basis IN ('per_100g', 'per_100ml', 'per_serving')),
    serving_size numeric,
    serving_unit text,
    energy_kcal numeric,
    fat_g numeric,
    saturated_fat_g numeric,
    carbohydrates_g numeric,
    sugars_g numeric,
    fiber_g numeric,
    protein_g numeric,
    salt_g numeric,
    source text NOT NULL DEFAULT 'open_food_facts',
    UNIQUE (product_id, basis)
);

-- 7. Ürün alerjen beyanları (OFF etiketleri / ambalaj beyanı)
CREATE TABLE IF NOT EXISTS public.product_allergen_declarations (
    id uuid PRIMARY KEY DEFAULT gen_random_uuid(),
    product_id uuid NOT NULL REFERENCES public.products(id) ON DELETE CASCADE,
    restriction_code text NOT NULL REFERENCES public.restrictions(code) ON DELETE CASCADE,
    type text NOT NULL CHECK (type IN ('contains', 'traces')),
    source text NOT NULL CHECK (source IN ('off_tags', 'label_text', 'curated')),
    UNIQUE (product_id, restriction_code, type, source)
);

-- ============================================================================
-- ROW LEVEL SECURITY (RLS) — TÜM TABLOLARDA AÇIK, İSTEMCİYE VARSAYILAN RED
-- ============================================================================
ALTER TABLE public.restrictions ENABLE ROW LEVEL SECURITY;
ALTER TABLE public.ingredients ENABLE ROW LEVEL SECURITY;
ALTER TABLE public.ingredient_aliases ENABLE ROW LEVEL SECURITY;
ALTER TABLE public.ingredient_rules ENABLE ROW LEVEL SECURITY;
ALTER TABLE public.products ENABLE ROW LEVEL SECURITY;
ALTER TABLE public.product_ingredients ENABLE ROW LEVEL SECURITY;
ALTER TABLE public.nutrition_facts ENABLE ROW LEVEL SECURITY;
ALTER TABLE public.product_allergen_declarations ENABLE ROW LEVEL SECURITY;

-- ============================================================================
-- TOHUM VERİ: Türk Gıda Kodeksi 14 Ana Alerjen + Yaygın Kısıtlamalar
-- ============================================================================
INSERT INTO public.restrictions (code, name_tr, group_type, default_kind, is_major_allergen) VALUES
    ('gluten',       'Glüten (Buğday, Arpa, Çavdar, Yulaf)',        'allergen',  'medical',     true),
    ('milk',         'Süt ve Süt Ürünleri',                          'allergen',  'allergy',     true),
    ('egg',          'Yumurta',                                      'allergen',  'allergy',     true),
    ('nuts',         'Sert Kabuklu Yemişler (Fındık, Badem, Ceviz)', 'allergen',  'allergy',     true),
    ('peanut',       'Yer Fıstığı',                                  'allergen',  'allergy',     true),
    ('soy',          'Soya',                                         'allergen',  'allergy',     true),
    ('sesame',       'Susam',                                        'allergen',  'allergy',     true),
    ('fish',         'Balık',                                        'allergen',  'allergy',     true),
    ('crustaceans',  'Kabuklular (Karides, Yengeç)',                 'allergen',  'allergy',     true),
    ('molluscs',     'Yumuşakçalar (Midye, Kalamar)',                'allergen',  'allergy',     true),
    ('celery',       'Kereviz',                                      'allergen',  'allergy',     true),
    ('mustard',      'Hardal',                                       'allergen',  'allergy',     true),
    ('lupin',        'Acı Bakla (Lupin)',                            'allergen',  'allergy',     true),
    ('sulphites',    'Kükürt Dioksit ve Sülfitler',                  'allergen',  'allergy',     true),
    ('lactose',      'Laktoz',                                       'substance', 'intolerance', false),
    ('vegan',        'Vegan Beslenme',                               'diet',      'preference',  false),
    ('vegetarian',   'Vejetaryen Beslenme',                          'diet',      'preference',  false),
    ('palm_oil',     'Palm Yağı İçermesin',                          'substance', 'preference',  false)
ON CONFLICT (code) DO NOTHING;
