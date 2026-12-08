"""Ortak ürün ve besin verisi deposu (Supabase PostgreSQL + yerel tohum kataloğu).

Sorumluluklar:
- `database/seed/demo_products.json` içindeki küratörlü 4 demo kategorisini
  (bisküvi, çikolata, süt/içecekler, ekmek) bellek içi ortak havuz olarak yükler.
- Supabase yapılandırılmış ve erişilebilirse ortak `products` / `nutrition_facts`
  tablolarıyla senkronize okuma/yazma yapar; geçici ağ/şema hatalarında sistemin
  çalışmasını engellemeden yerel havuza düşer.
- Kullanıcının uygulama içinden eklediği/tamamladığı ürünleri (`POST /v1/products`)
  hem Supabase'e hem bellek havuzuna kaydeder.
"""

from __future__ import annotations

from datetime import datetime, timezone
from functools import lru_cache
import json
import logging
from pathlib import Path
from typing import Any

from app.errors import AppError
from app.schemas.product import (
    DataQualityLevel,
    DeclaredAllergen,
    NutritionFactsItem,
    ProductDataQuality,
    ProductQuantity,
    ProductResponse,
    ProductScores,
    ProductSourceInfo,
)
from app.services.supabase_db import SupabaseDatabaseClient, get_supabase_db

logger = logging.getLogger(__name__)

# Standart 4 demo kategorisi + OFF alt kategori eşleme haritası
STANDARD_CATEGORIES: list[tuple[str, str]] = [
    ("en:biscuits", "Bisküvi ve Gofret"),
    ("en:chocolates", "Çikolata ve Kakao Bar"),
    ("en:dairy", "Süt Ürünleri ve Bitkisel İçecekler"),
    ("en:breads", "Ekmek, Kraker ve Tahıl Patlağı"),
]

_CATEGORY_FAMILY_KEYWORDS: list[tuple[str, tuple[str, ...]]] = [
    (
        "en:biscuits",
        (
            "biscuit",
            "cookie",
            "wafer",
            "gofret",
            "biskuvi",
            "kurabiye",
            "cracker",
        ),
    ),
    (
        "en:chocolates",
        (
            "chocolate",
            "cocoa-bar",
            "cikolata",
            "praline",
        ),
    ),
    (
        "en:dairy",
        (
            "dairy",
            "milk",
            "kefir",
            "yogurt",
            "yoghurt",
            "ayran",
            "plant-based-milk",
            "sut",
        ),
    ),
    (
        "en:breads",
        (
            "bread",
            "ekmek",
            "toast",
            "rice-cake",
            "puffed-rice",
            "galeta",
            "crispbread",
        ),
    ),
]


def resolve_category_family(category_tag: str | None) -> str | None:
    """OFF'un ayrıntılı kategori etiketini (ör. `en:cocoa-biscuits`) ana kategoriye bağlar."""
    if not category_tag or not category_tag.strip():
        return None
    lowered = category_tag.strip().lower()
    for canonical, _ in STANDARD_CATEGORIES:
        if lowered == canonical:
            return canonical
    for canonical, keywords in _CATEGORY_FAMILY_KEYWORDS:
        if any(kw in lowered for kw in keywords):
            return canonical
    return lowered


def expand_matching_category_tags(category_tag: str | None) -> list[str]:
    """Önce tam kategori, ardından eşleşen ana demo kategorisini döner."""
    if not category_tag or not category_tag.strip():
        return []
    raw = category_tag.strip().lower()
    family = resolve_category_family(raw)
    if family and family != raw:
        return [raw, family]
    return [raw]


def _default_demo_products_path() -> Path:
    return Path(__file__).resolve().parents[3] / "database" / "seed" / "demo_products.json"


def compute_product_data_quality(
    *,
    ingredients_text: str | None,
    nutrition: list[NutritionFactsItem],
    quantity: ProductQuantity | None,
) -> ProductDataQuality:
    """Ürün içerik ve besin verisi yeterlilik seviyelerini deterministik hesaplar."""
    issues: list[str] = []

    ing_clean = (ingredients_text or "").strip()
    ing_quality: DataQualityLevel
    if not ing_clean:
        ing_quality = "insufficient"
        issues.append("İçerik listesi bulunmuyor.")
    elif len(ing_clean) < 12:
        ing_quality = "partial"
        issues.append("İçerik listesi çok kısa; ürün ambalajını kontrol edin.")
    else:
        ing_quality = "sufficient"

    primary_nutrition = next(
        (n for n in nutrition if n.basis in ("per_100g", "per_100ml")),
        nutrition[0] if nutrition else None,
    )
    nut_quality: DataQualityLevel
    if primary_nutrition is None:
        nut_quality = "insufficient"
        issues.append("Besin değeri verisi bulunmuyor.")
    else:
        core_fields = [
            primary_nutrition.energy_kcal,
            primary_nutrition.fat_g,
            primary_nutrition.saturated_fat_g,
            primary_nutrition.carbohydrates_g,
            primary_nutrition.sugars_g,
            primary_nutrition.protein_g,
            primary_nutrition.salt_g,
        ]
        present = sum(1 for v in core_fields if v is not None)
        if present >= 5:
            nut_quality = "sufficient"
        elif present >= 2:
            nut_quality = "partial"
            issues.append("Bazı besin değerleri eksik.")
        else:
            nut_quality = "insufficient"
            issues.append("Besin değerleri karşılaştırma için yetersiz.")

        if primary_nutrition.fiber_g is None:
            issues.append("Lif (fiber) besin değeri eksik.")

    if quantity is None or quantity.unit not in ("g", "ml"):
        issues.append("Ürün miktar birimi (g/ml) belirtilmemiş.")

    return ProductDataQuality(
        ingredients=ing_quality,
        nutrition=nut_quality,
        issues=issues,
    )


def load_demo_products(seed_path: Path | None = None) -> list[ProductResponse]:
    """`database/seed/demo_products.json` dosyasından küratörlü ürünleri yükler."""
    path = seed_path or _default_demo_products_path()
    if not path.exists():
        return []

    raw_list: list[dict[str, Any]] = json.loads(path.read_text(encoding="utf-8"))
    products: list[ProductResponse] = []
    for item in raw_list:
        raw_q = item.get("quantity")
        quantity = ProductQuantity.model_validate(raw_q) if isinstance(raw_q, dict) else None
        nutrition = [
            NutritionFactsItem.model_validate(n)
            for n in item.get("nutrition", [])
            if isinstance(n, dict)
        ]
        allergens = [
            DeclaredAllergen.model_validate(a)
            for a in item.get("declared_allergens", [])
            if isinstance(a, dict)
        ]
        raw_scores = item.get("scores")
        scores = (
            ProductScores.model_validate(raw_scores)
            if isinstance(raw_scores, dict)
            else None
        )
        ingredients_text = item.get("ingredients_text")
        quality = compute_product_data_quality(
            ingredients_text=ingredients_text,
            nutrition=nutrition,
            quantity=quantity,
        )
        products.append(
            ProductResponse(
                barcode=str(item["barcode"]),
                name=str(item["name"]),
                brand=item.get("brand"),
                category_tag=item.get("category_tag"),
                quantity=quantity,
                ingredients_text=ingredients_text,
                ingredients_lang=item.get("ingredients_lang", "tr"),
                declared_allergens=allergens,
                nutrition=nutrition,
                scores=scores,
                data_quality=quality,
                source=ProductSourceInfo(
                    type="curated",
                    label_tr="FoodWise Doğrulanmış Katalog",
                    verification="curated",
                    last_modified="2026-12-08T00:00:00Z",
                    attribution="FoodWise ortak ürün ve besin kataloğu (demo/küratörlü veri).",
                ),
                cached=True,
            )
        )
    return products


class ProductCatalogStore:
    """Supabase + yerel küratörlü/eklenmiş ürünleri tek katmanda yönetir."""

    def __init__(
        self,
        *,
        supabase_db: SupabaseDatabaseClient | None = None,
        seed_products: list[ProductResponse] | None = None,
    ) -> None:
        self._db = supabase_db
        loaded = seed_products if seed_products is not None else load_demo_products()
        self._local_by_barcode: dict[str, ProductResponse] = {
            p.barcode: p for p in loaded
        }

    async def get_by_barcode(self, barcode: str) -> ProductResponse | None:
        """Önce yerel güncellenmiş/küratörlü kayda, sonra Supabase'e bakar."""
        if self._db is not None and self._db.is_configured:
            try:
                remote = await self._db.get_product_by_barcode(barcode)
                if remote is not None:
                    self._local_by_barcode[remote.barcode] = remote
                    return remote
            except AppError as exc:
                logger.warning(
                    "Supabase ürün okuma atlandı (%s), yerel katalog kullanılıyor.",
                    exc.code,
                )
        return self._local_by_barcode.get(barcode)

    async def save_product(
        self,
        product: ProductResponse,
        *,
        persist_remote: bool = True,
    ) -> tuple[ProductResponse, bool]:
        """Ürünü yerel havuza ve mümkünse Supabase'e kaydeder; `(ürün, supabase_kaydedildi)` döner."""
        stamped = product.model_copy(
            update={
                "source": product.source.model_copy(
                    update={
                        "last_modified": product.source.last_modified
                        or datetime.now(timezone.utc).isoformat().replace("+00:00", "Z")
                    }
                )
            }
        )
        self._local_by_barcode[stamped.barcode] = stamped

        saved_to_supabase = False
        if persist_remote and self._db is not None and self._db.is_configured:
            try:
                await self._db.upsert_product(stamped)
                saved_to_supabase = True
            except AppError as exc:
                logger.warning(
                    "Supabase ürün yazma başarısız (%s); ürün yerel havuzda tutuldu.",
                    exc.code,
                )

        return stamped, saved_to_supabase

    async def list_candidates_for_category(
        self,
        category_tag: str | None,
    ) -> list[ProductResponse]:
        """Verilen kategori (ve ana kategori ailesi) için tekilleştirilmiş adayları döner."""
        tags = expand_matching_category_tags(category_tag)
        if not tags:
            return []

        target_family = resolve_category_family(category_tag)
        by_barcode: dict[str, ProductResponse] = {}

        # 1. Yerel küratörlü/önbellekli ürünler
        for p in self._local_by_barcode.values():
            if p.source.type not in ("off", "open_food_facts", "curated"):
                continue
            p_tag = (p.category_tag or "").strip().lower()
            p_family = resolve_category_family(p_tag)
            if p_tag in tags or (target_family is not None and p_family == target_family):
                by_barcode[p.barcode] = p

        # 2. Supabase'deki ortak ürünler (varsa yerel kopyayı güncel veriyle birleştir)
        if self._db is not None and self._db.is_configured:
            try:
                remote_items = await self._db.list_products_by_categories(tags)
                for item in remote_items:
                    by_barcode[item.barcode] = item
            except AppError as exc:
                logger.warning(
                    "Supabase kategori listeleme atlandı (%s), yerel katalog kullanılıyor.",
                    exc.code,
                )

        return list(by_barcode.values())


@lru_cache(maxsize=1)
def get_product_store() -> ProductCatalogStore:
    return ProductCatalogStore(supabase_db=get_supabase_db())
