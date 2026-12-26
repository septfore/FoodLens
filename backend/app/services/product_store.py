"""Ortak ürün, marka grubu ve besin verisi deposu (Supabase PostgreSQL + gerçek OFF kataloğu).

Sorumluluklar:
- `database/seed/curated_brand_products.csv` (gerçek Open Food Facts Türkiye
  ürünleri ve marka karşılaştırma grupları) dosyasını yerel başlangıç havuzu
  olarak yükler.
- Eski sentetik `database/seed/demo_products.json` dosyası canlı uygulamada
  YÜKLENMEZ; yalnızca izole Aşama 9 birim testleri için `include_demo_products=True`
  verildiğinde okunur.
- Supabase yapılandırılmış ve erişilebilirse ortak `products`, `nutrition_facts`
  ve `product_groups` tablolarıyla senkronize okuma/yazma yapar; geçici ağ veya
  migrasyon eksikliklerinde sistemin çalışmasını kesmeden yerel havuza düşer.
- Kullanıcının uygulama içinden eklediği/tamamladığı ürünleri (`POST /v1/products`)
  hem Supabase'e hem yerel havuza kaydeder.
"""

from __future__ import annotations

import asyncio
import csv
from dataclasses import dataclass, field
from datetime import datetime, timezone
from functools import lru_cache
import json
import logging
import os
from pathlib import Path
from typing import Any

from app.errors import AppError
from app.schemas.alternative import ProductGroupOut
from app.schemas.product import (
    DataQualityLevel,
    DeclaredAllergen,
    NutritionBasis,
    NutritionFactsItem,
    ProductDataQuality,
    ProductQuantity,
    ProductResponse,
    ProductScores,
    ProductSourceInfo,
)
from app.services.dictionary_loader import IngredientDictionary, get_ingredient_dictionary
from app.services.off_normalizer import normalize_barcode
from app.services.rule_engine import evaluate_product_ingredients
from app.services.supabase_db import SupabaseDatabaseClient, get_supabase_db

logger = logging.getLogger(__name__)

# Standart 4 demo kategorisi + OFF alt kategori eşleme haritası
STANDARD_CATEGORIES: list[tuple[str, str]] = [
    ("en:biscuits", "Bisküvi ve Gofret"),
    ("en:chocolates", "Çikolata ve Kakao Bar"),
    ("en:dairy", "Süt Ürünleri ve Bitkisel İçecekler"),
    ("en:breads", "Ekmek, Kraker ve Tahıl Patlağı"),
]

# Standart 6 marka bazlı karşılaştırma grubu
STANDARD_PRODUCT_GROUPS: list[ProductGroupOut] = [
    ProductGroupOut(
        key="milk_plain_200ml",
        name_tr="200 ml Sade Süt",
        parent_category_tag="en:dairy",
        expected_unit="ml",
        target_pack_value=200,
        pack_tolerance_pct=25,
    ),
    ProductGroupOut(
        key="milk_plain_1l",
        name_tr="1 L Sade Süt",
        parent_category_tag="en:dairy",
        expected_unit="ml",
        target_pack_value=1000,
        pack_tolerance_pct=25,
    ),
    ProductGroupOut(
        key="milk_cocoa_200ml",
        name_tr="200 ml Kakaolu Süt",
        parent_category_tag="en:dairy",
        expected_unit="ml",
        target_pack_value=200,
        pack_tolerance_pct=25,
    ),
    ProductGroupOut(
        key="biscuit_cocoa_classic",
        name_tr="Kakaolu Bisküvi ve Gofret",
        parent_category_tag="en:biscuits",
        expected_unit="g",
        target_pack_value=145,
        pack_tolerance_pct=35,
    ),
    ProductGroupOut(
        key="chocolate_dark",
        name_tr="Bitter Çikolata",
        parent_category_tag="en:chocolates",
        expected_unit="g",
        target_pack_value=75,
        pack_tolerance_pct=40,
    ),
    ProductGroupOut(
        key="cracker_bread",
        name_tr="Kraker, Grissini ve Gevrek",
        parent_category_tag="en:breads",
        expected_unit="g",
        target_pack_value=100,
        pack_tolerance_pct=60,
    ),
]

_CATEGORY_FAMILY_KEYWORDS: list[tuple[str, tuple[str, ...]]] = [
    (
        "en:biscuits",
        ("biscuit", "cookie", "wafer", "gofret", "biskuvi", "kurabiye"),
    ),
    (
        "en:chocolates",
        ("dark-chocolate", "milk-chocolate", "white-chocolate", "cocoa-bar", "cikolata", "praline"),
    ),
    (
        "en:dairy",
        (
            "dairy",
            "milk",
            "kefir",
            "ayran",
            "plant-based-milk",
            "sut",
        ),
    ),
    (
        "en:breads",
        ("bread", "ekmek", "toast", "rice-cake", "puffed-rice", "galeta", "crispbread", "cracker", "grissini"),
    ),
]

# Ayrı ürün tipleri — yanlışlıkla geniş aileye (ör. chocolate-spreads -> chocolates) düşmemeli!
_DISTINCT_NON_FAMILY_MARKERS: tuple[str, ...] = (
    "spread",
    "butter",
    "paste",
    "tahini",
    "yogurt",
    "yoghurt",
    "cheese",
    "ice-cream",
    "chip",
    "sauce",
    "ketchup",
    "mayonnaise",
    "juice",
    "soda",
    "tea",
    "pasta",
    "cereal",
    "protein-bar",
)


def resolve_category_family(category_tag: str | None) -> str | None:
    """OFF'un ayrıntılı kategori etiketini (ör. `en:cocoa-biscuits`) yalnızca
    gerçekten ait olduğu ana kategoriye bağlar; sürülebilir krema, yoğurt,
    cips gibi ayrı ürün tiplerini asla başka aileye karıştırmaz."""
    if not category_tag or not category_tag.strip():
        return None
    lowered = category_tag.strip().lower()
    for canonical, _ in STANDARD_CATEGORIES:
        if lowered == canonical:
            return canonical
    if any(marker in lowered for marker in _DISTINCT_NON_FAMILY_MARKERS):
        return lowered
    # Sadece tablet çikolata / kakao barları `en:chocolates` ailesine gider
    if lowered == "en:chocolates" or (
        "chocolate" in lowered and "milk" not in lowered and "biscuit" not in lowered
    ):
        return "en:chocolates"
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


def _resolve_seed_dir() -> Path:
    env_seed = os.getenv("SEED_DIR", "").strip()
    if env_seed:
        return Path(env_seed)
    return Path(__file__).resolve().parents[3] / "database" / "seed"


def _default_demo_products_path() -> Path:
    return _resolve_seed_dir() / "demo_products.json"


def _default_brand_csv_path() -> Path:
    return _resolve_seed_dir() / "curated_brand_products.csv"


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


def _parse_csv_float(raw: str | None) -> float | None:
    if raw is None:
        return None
    cleaned = raw.strip().replace(",", ".")
    if not cleaned:
        return None
    try:
        return float(cleaned)
    except ValueError:
        return None


def _parse_csv_int(raw: str | None) -> int | None:
    val = _parse_csv_float(raw)
    return int(val) if val is not None else None


@dataclass
class BrandCsvLoadResult:
    groups: list[ProductGroupOut] = field(default_factory=list)
    products: list[ProductResponse] = field(default_factory=list)
    errors: list[str] = field(default_factory=list)
    warnings: list[str] = field(default_factory=list)
    unknown_ingredients_by_barcode: dict[str, list[str]] = field(default_factory=dict)


def load_brand_products_csv(
    csv_path: Path | None = None,
    *,
    dictionary: IngredientDictionary | None = None,
) -> BrandCsvLoadResult:
    """`curated_brand_products.csv` dosyasını doğrular, grupları ve ürünleri yükler.

    UTF-8 BOM (`utf-8-sig`) destekli olduğu için Excel'den kaydedilen Türkçe
    CSV dosyaları da sorunsuz okunur.
    """
    path = csv_path or _default_brand_csv_path()
    result = BrandCsvLoadResult()
    if not path.exists():
        return result

    dict_ref = dictionary or get_ingredient_dictionary()
    groups_by_key: dict[str, ProductGroupOut] = {
        g.key: g for g in STANDARD_PRODUCT_GROUPS
    }
    seen_barcodes: set[str] = set()

    with path.open("r", encoding="utf-8-sig", newline="") as f:
        reader = csv.DictReader(f)
        for row_num, row in enumerate(reader, start=2):
            if not row or all(not (v or "").strip() for v in row.values()):
                continue

            group_key = (row.get("product_group_key") or "").strip().lower()
            group_name = (row.get("group_name_tr") or "").strip()
            parent_cat = (row.get("parent_category_tag") or "").strip().lower()
            brand = (row.get("brand") or "").strip() or None
            name = (row.get("name") or "").strip()
            raw_barcode = (row.get("barcode") or "").strip()
            barcode = normalize_barcode(raw_barcode)
            unit = (row.get("quantity_unit") or "").strip().lower()
            q_val = _parse_csv_float(row.get("quantity_value"))
            ingredients_text = (row.get("ingredients_text") or "").strip()

            if not barcode:
                result.errors.append(
                    f"Satır {row_num}: Geçersiz barkod ('{raw_barcode}'). 8-14 hane rakam olmalı."
                )
                continue
            if barcode in seen_barcodes:
                result.warnings.append(
                    f"Satır {row_num}: Yinelenen barkod ({barcode}); son satır geçerli olacak."
                )
            seen_barcodes.add(barcode)

            if not name:
                result.errors.append(f"Satır {row_num} ({barcode}): Ürün adı boş.")
                continue
            if unit not in ("g", "ml"):
                result.errors.append(
                    f"Satır {row_num} ({barcode}): quantity_unit yalnızca 'g' veya 'ml' olabilir."
                )
                continue
            if not ingredients_text:
                result.errors.append(
                    f"Satır {row_num} ({barcode}): ingredients_text boş olamaz."
                )
                continue

            energy = _parse_csv_float(row.get("energy_kcal"))
            fat = _parse_csv_float(row.get("fat_g"))
            sat_fat = _parse_csv_float(row.get("saturated_fat_g"))
            carbs = _parse_csv_float(row.get("carbohydrates_g"))
            sugars = _parse_csv_float(row.get("sugars_g"))
            fiber = _parse_csv_float(row.get("fiber_g"))
            protein = _parse_csv_float(row.get("protein_g"))
            salt = _parse_csv_float(row.get("salt_g"))

            # Tutarlılık kontrolleri (sayısal yazım hatalarını yüklemeden önce yakalar!)
            for field_name, val in (
                ("energy_kcal", energy),
                ("fat_g", fat),
                ("saturated_fat_g", sat_fat),
                ("carbohydrates_g", carbs),
                ("sugars_g", sugars),
                ("fiber_g", fiber),
                ("protein_g", protein),
                ("salt_g", salt),
            ):
                if val is not None and val < 0:
                    result.errors.append(
                        f"Satır {row_num} ({barcode}): {field_name} negatif olamaz ({val})."
                    )

            if fat is not None and sat_fat is not None and sat_fat > fat + 0.05:
                result.errors.append(
                    f"Satır {row_num} ({barcode}): Doymuş yağ ({sat_fat} g), toplam yağdan ({fat} g) büyük olamaz."
                )
            if carbs is not None and sugars is not None and sugars > carbs + 0.05:
                result.errors.append(
                    f"Satır {row_num} ({barcode}): Şeker ({sugars} g), toplam karbonhidrattan ({carbs} g) büyük olamaz."
                )

            if group_key and group_key not in groups_by_key:
                groups_by_key[group_key] = ProductGroupOut(
                    key=group_key,
                    name_tr=group_name or group_key.replace("_", " ").title(),
                    parent_category_tag=parent_cat or "en:snacks",
                    expected_unit=unit,  # type: ignore[arg-type]
                    target_pack_value=q_val,
                )

            basis: NutritionBasis = "per_100ml" if unit == "ml" else "per_100g"
            has_nutrition = any(
                v is not None
                for v in (energy, fat, sat_fat, carbs, sugars, fiber, protein, salt)
            )
            nutrition = (
                [
                    NutritionFactsItem(
                        basis=basis,
                        energy_kcal=energy,
                        fat_g=fat,
                        saturated_fat_g=sat_fat,
                        carbohydrates_g=carbs,
                        sugars_g=sugars,
                        fiber_g=fiber,
                        protein_g=protein,
                        salt_g=salt,
                    )
                ]
                if has_nutrition
                else []
            )

            quantity = ProductQuantity(
                value=q_val,
                unit=unit,
                raw=f"{q_val:g} {unit}" if q_val is not None else unit,
            )

            grade_raw = (row.get("nutriscore_grade") or "").strip().upper()
            grade = grade_raw if grade_raw in ("A", "B", "C", "D", "E") else None
            nova = _parse_csv_int(row.get("nova_group"))
            if nova is not None and not (1 <= nova <= 4):
                nova = None
            scores = (
                ProductScores(
                    nutriscore_grade=grade,
                    nova_group=nova,
                    source="curated",
                )
                if (grade is not None or nova is not None)
                else None
            )

            quality = compute_product_data_quality(
                ingredients_text=ingredients_text,
                nutrition=nutrition,
                quantity=quantity,
            )

            # Sözlük kapsam denetimi (tanınmayan içerik varsa kullanıcıya raporla)
            eval_check = evaluate_product_ingredients(
                ingredients_text=ingredients_text,
                restrictions=[],
                dictionary=dict_ref,
            )
            if eval_check.unknown_ingredients:
                result.unknown_ingredients_by_barcode[barcode] = (
                    eval_check.unknown_ingredients
                )
                result.warnings.append(
                    f"Satır {row_num} ({barcode} · {name}): Sözlükte tanınmayan içerik: "
                    f"{', '.join(eval_check.unknown_ingredients)}"
                )

            result.products.append(
                ProductResponse(
                    barcode=barcode,
                    name=name,
                    brand=brand,
                    category_tag=parent_cat or None,
                    product_group_key=group_key or None,
                    quantity=quantity,
                    ingredients_text=ingredients_text,
                    ingredients_lang="tr",
                    declared_allergens=[],
                    nutrition=nutrition,
                    scores=scores,
                    data_quality=quality,
                    source=ProductSourceInfo(
                        type="curated",
                        label_tr="Open Food Facts Türkiye (Küratörlü)",
                        verification="curated",
                        last_modified="2026-12-21T00:00:00Z",
                        attribution="Open Food Facts Türkiye gerçek barkodlu ürün verilerinden derlenmiştir (ODbL).",
                    ),
                    cached=True,
                )
            )

    result.groups = list(groups_by_key.values())
    return result


def load_demo_products(seed_path: Path | None = None) -> list[ProductResponse]:
    """`database/seed/demo_products.json` dosyasından küratörlü ürünleri yükler."""
    path = seed_path or _default_demo_products_path()
    if not path.exists():
        return []

    raw_list: list[dict[str, Any]] = json.loads(path.read_text(encoding="utf-8"))
    products: list[ProductResponse] = []
    for item in raw_list:
        raw_q = item.get("quantity")
        quantity = (
            ProductQuantity.model_validate(raw_q) if isinstance(raw_q, dict) else None
        )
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
                product_group_key=item.get("product_group_key"),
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
    """Supabase + yerel küratörlü/marka grubu ürünlerini tek katmanda yönetir."""

    def __init__(
        self,
        *,
        supabase_db: SupabaseDatabaseClient | None = None,
        seed_products: list[ProductResponse] | None = None,
        include_demo_products: bool = False,
        include_brand_csv: bool = True,
    ) -> None:
        self._db = supabase_db
        self._groups_by_key: dict[str, ProductGroupOut] = {
            g.key: g for g in STANDARD_PRODUCT_GROUPS
        }
        self._local_by_barcode: dict[str, ProductResponse] = {}

        if seed_products is not None:
            for p in seed_products:
                self._local_by_barcode[p.barcode] = p
        else:
            if include_demo_products:
                for p in load_demo_products():
                    self._local_by_barcode[p.barcode] = p
            if include_brand_csv:
                brand_data = load_brand_products_csv()
                for g in brand_data.groups:
                    self._groups_by_key[g.key] = g
                for p in brand_data.products:
                    self._local_by_barcode[p.barcode] = p

    async def list_product_groups(self) -> list[ProductGroupOut]:
        """Yerel ve Supabase marka karşılaştırma gruplarını birleştirip döner."""
        merged = dict(self._groups_by_key)
        if self._db is not None and self._db.is_configured:
            try:
                remote = await self._db.list_product_groups()
                for g in remote:
                    merged[g.key] = g
            except AppError as exc:
                logger.warning(
                    "Supabase product_groups okuma atlandı (%s), yerel gruplar kullanılıyor.",
                    exc.code,
                )
        return list(merged.values())

    async def get_product_group(self, group_key: str | None) -> ProductGroupOut | None:
        if not group_key or not group_key.strip():
            return None
        cleaned = group_key.strip().lower()
        if cleaned in self._groups_by_key:
            return self._groups_by_key[cleaned]
        groups = await self.list_product_groups()
        for g in groups:
            if g.key == cleaned:
                return g
        return None

    async def save_product_group(self, group: ProductGroupOut) -> ProductGroupOut:
        self._groups_by_key[group.key] = group
        if self._db is not None and self._db.is_configured:
            try:
                await self._db.upsert_product_group(group)
            except AppError as exc:
                logger.warning(
                    "Supabase product_groups yazma atlandı (%s); grup yerelde tutuldu.",
                    exc.code,
                )
        return group

    async def get_by_barcode(self, barcode: str) -> ProductResponse | None:
        """Önce Supabase'e, ulaşılamazsa yerel küratörlü/marka kataloğuna bakar."""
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
                        or datetime.now(timezone.utc)
                        .isoformat()
                        .replace("+00:00", "Z")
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

    async def cache_off_products(
        self,
        products: list[ProductResponse],
        *,
        max_remote_writes: int = 8,
    ) -> int:
        """Canlı OFF aramasından gelen ürünleri küratörlü kayıtları ezmeden önbellekler."""
        to_persist: list[ProductResponse] = []
        for product in products:
            existing = self._local_by_barcode.get(product.barcode)
            if existing is not None and existing.source.type == "curated":
                continue
            is_new = existing is None
            self._local_by_barcode[product.barcode] = product
            if is_new and len(to_persist) < max_remote_writes:
                to_persist.append(product)

        if not to_persist or self._db is None or not self._db.is_configured:
            return 0

        async def _persist_one(item: ProductResponse) -> bool:
            try:
                existing_remote = await self._db.get_product_by_barcode(item.barcode)
                if existing_remote is not None and existing_remote.source.type == "curated":
                    self._local_by_barcode[existing_remote.barcode] = existing_remote
                    return False
                await self._db.upsert_product(item)
                return True
            except AppError as exc:
                logger.warning(
                    "OFF arama ürünü Supabase'e yazılamadı (%s · %s).",
                    item.barcode,
                    exc.code,
                )
                return False

        results = await asyncio.gather(*(_persist_one(item) for item in to_persist))
        return sum(1 for ok in results if ok)

    async def list_candidates_for_group(
        self,
        group_key: str | None,
    ) -> list[ProductResponse]:
        """Aynı `product_group_key` içindeki tüm markaları tekilleştirerek döner."""
        if not group_key or not group_key.strip():
            return []
        cleaned = group_key.strip().lower()
        by_barcode: dict[str, ProductResponse] = {}

        for p in self._local_by_barcode.values():
            if p.source.type not in ("off", "open_food_facts", "curated"):
                continue
            if (p.product_group_key or "").strip().lower() == cleaned:
                by_barcode[p.barcode] = p

        if self._db is not None and self._db.is_configured:
            try:
                remote_items = await self._db.list_products_by_group(cleaned)
                for item in remote_items:
                    by_barcode[item.barcode] = item
            except AppError as exc:
                logger.warning(
                    "Supabase grup listeleme atlandı (%s), yerel marka kataloğu kullanılıyor.",
                    exc.code,
                )

        return list(by_barcode.values())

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

        for p in self._local_by_barcode.values():
            if p.source.type not in ("off", "open_food_facts", "curated"):
                continue
            p_tag = (p.category_tag or "").strip().lower()
            p_family = resolve_category_family(p_tag)
            if p_tag in tags or (target_family is not None and p_family == target_family):
                by_barcode[p.barcode] = p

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
