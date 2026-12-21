"""Demo kategori ve marka bazlı karşılaştırma ürünlerini Supabase'e yükleyen tohum betiği.

Kullanım (PowerShell):
    cd c:\\Projects\\FoodLens\\backend

    # 1) Sadece CSV doğrulama (Supabase'e yazmadan):
    .\\.venv\\Scripts\\python -m scripts.seed_products --brand-csv --validate-only

    # 2) Küratörlü demo + marka bazlı CSV ürünlerini Supabase'e yükle:
    .\\.venv\\Scripts\\python -m scripts.seed_products --brand-csv

    # 3) Kendi özel CSV dosyanızı doğrulayıp yükle:
    .\\.venv\\Scripts\\python -m scripts.seed_products --brand-csv-path ..\\database\\seed\\curated_brand_products.csv

    # 4) İsteğe bağlı: Open Food Facts Türkiye ürünlerinden ek örnek çek:
    .\\.venv\\Scripts\\python -m scripts.seed_products --fetch-off --per-category 5

Politika uyumu:
- Her OFF isteğinde tanımlayıcı `User-Agent` kullanılır.
- İstekler arasında güvenli bekleme süresi (`--delay-seconds`, varsayılan 6 sn)
  uygulanır; anlık arama yapılmaz.
"""

from __future__ import annotations

import argparse
import asyncio
import sys
from pathlib import Path

import httpx

# `python scripts/seed_products.py` doğrudan çağrıldığında `app` paketini bulsun
_BACKEND_ROOT = Path(__file__).resolve().parents[1]
if str(_BACKEND_ROOT) not in sys.path:
    sys.path.insert(0, str(_BACKEND_ROOT))

from app.config import get_settings
from app.errors import AppError
from app.services.off_client import OFF_REQUESTED_FIELDS
from app.services.off_normalizer import normalize_barcode, normalize_off_product
from app.services.product_store import (
    STANDARD_CATEGORIES,
    load_brand_products_csv,
    load_demo_products,
)
from app.services.supabase_db import SupabaseDatabaseClient


async def _fetch_off_category_samples(
    *,
    category_tag: str,
    limit: int,
    user_agent: str,
    base_url: str,
    timeout: float,
) -> list:
    """OFF v2 arama ucuyla tek bir kategori için sınırlı sayıda Türkiye ürünü çeker."""
    url = f"{base_url.rstrip('/')}/api/v2/search"
    params = {
        "categories_tags_en": category_tag.removeprefix("en:"),
        "countries_tags_en": "turkey",
        "page_size": str(max(1, min(limit * 2, 20))),
        "fields": f"code,{OFF_REQUESTED_FIELDS}",
    }
    headers = {
        "User-Agent": user_agent,
        "Accept": "application/json",
    }

    async with httpx.AsyncClient(timeout=timeout) as client:
        resp = await client.get(url, headers=headers, params=params)
        if resp.status_code != 200:
            print(f"  [UYARI] OFF {category_tag} isteği HTTP {resp.status_code} döndü.")
            return []
        payload = resp.json()

    raw_products = payload.get("products")
    if not isinstance(raw_products, list):
        return []

    normalized = []
    for raw in raw_products:
        if not isinstance(raw, dict):
            continue
        barcode = normalize_barcode(str(raw.get("code") or ""))
        if not barcode:
            continue
        product = normalize_off_product(barcode, raw)
        if product.data_quality.ingredients != "sufficient":
            continue
        if not product.nutrition:
            continue
        if not product.category_tag:
            product = product.model_copy(update={"category_tag": category_tag})
        normalized.append(product)
        if len(normalized) >= limit:
            break
    return normalized


async def run_seed(
    *,
    include_demo: bool,
    include_brand_csv: bool,
    brand_csv_path: Path | None,
    validate_only: bool,
    fetch_off: bool,
    per_category: int,
    delay_seconds: float,
) -> int:
    brand_result = None
    if include_brand_csv or brand_csv_path is not None:
        brand_result = load_brand_products_csv(brand_csv_path)
        print(
            f"[CSV] Marka karşılaştırma dosyası okundu: "
            f"{len(brand_result.groups)} grup, {len(brand_result.products)} ürün."
        )
        for warning in brand_result.warnings:
            print(f"  [UYARI] {warning}")
        if brand_result.errors:
            print(f"[HATA] CSV doğrulamasında {len(brand_result.errors)} hata bulundu:")
            for err in brand_result.errors:
                print(f"  - {err}")
            return 1
        print("[OK] CSV doğrulaması hatasız geçti.")
        if validate_only:
            return 0

    settings = get_settings()
    db = SupabaseDatabaseClient(settings)
    if not db.is_configured:
        print(
            "[HATA] Supabase yapılandırılmamış. `backend/.env` içine "
            "SUPABASE_URL ve SUPABASE_SECRET_KEY ekleyin."
        )
        return 1

    if include_demo:
        demo_products = load_demo_products()
        print(f"\n1) {len(demo_products)} genel kategori demo ürünü yükleniyor...")
        ok_count = 0
        for product in demo_products:
            try:
                await db.upsert_product(product)
                ok_count += 1
                print(
                    f"  [OK] {product.barcode} — {product.name} ({product.category_tag})"
                )
            except AppError as exc:
                print(f"  [HATA] {product.barcode}: {exc.code} — {exc.message}")
                if exc.code == "SCHEMA_NOT_MIGRATED":
                    return 1
        print(f"Genel demo yükleme bitti: {ok_count}/{len(demo_products)} başarılı.")

    if brand_result is not None:
        print(
            f"\n2) {len(brand_result.groups)} marka grubu ve "
            f"{len(brand_result.products)} marka ürünü Supabase'e yükleniyor..."
        )
        for group in brand_result.groups:
            try:
                await db.upsert_product_group(group)
                print(f"  [GRUP OK] {group.key} — {group.name_tr}")
            except AppError as exc:
                print(
                    f"  [GRUP UYARI] {group.key}: {exc.code} — {exc.message} "
                    "(002_product_groups.sql migrasyonunu çalıştırdığınızdan emin olun)"
                )

        b_ok = 0
        for product in brand_result.products:
            try:
                await db.upsert_product(product)
                b_ok += 1
                print(
                    f"  [MARKA OK] {product.barcode} — {product.brand} / "
                    f"{product.name} [{product.product_group_key}]"
                )
            except AppError as exc:
                print(f"  [HATA] {product.barcode}: {exc.code} — {exc.message}")
                if exc.code == "SCHEMA_NOT_MIGRATED":
                    return 1
        print(
            f"Marka CSV yükleme bitti: {b_ok}/{len(brand_result.products)} başarılı."
        )

    if fetch_off:
        print(
            f"\n3) Open Food Facts Türkiye ürünleri çekiliyor "
            f"(kategori başına en fazla {per_category}, bekleme {delay_seconds}s)..."
        )
        off_ok = 0
        for idx, (cat_tag, label_tr) in enumerate(STANDARD_CATEGORIES):
            if idx > 0 and delay_seconds > 0:
                await asyncio.sleep(delay_seconds)
            print(f"  Kategori: {label_tr} ({cat_tag})")
            samples = await _fetch_off_category_samples(
                category_tag=cat_tag,
                limit=per_category,
                user_agent=settings.off_user_agent,
                base_url=settings.off_base_url,
                timeout=max(settings.off_timeout_seconds, 12.0),
            )
            for item in samples:
                try:
                    await db.upsert_product(item)
                    off_ok += 1
                    print(f"    [OFF OK] {item.barcode} — {item.name}")
                except AppError as exc:
                    print(f"    [OFF HATA] {item.barcode}: {exc.code}")
        print(f"OFF tohumlama tamamlandı: {off_ok} ürün eklendi/güncellendi.")

    return 0


def main() -> None:
    parser = argparse.ArgumentParser(
        description="FoodWise demo kategori, marka CSV ve OFF ürün tohum betiği.",
    )
    parser.add_argument(
        "--brand-csv",
        action="store_true",
        help="database/seed/curated_brand_products.csv dosyasını doğrula ve Supabase'e yükle.",
    )
    parser.add_argument(
        "--brand-csv-path",
        type=Path,
        default=None,
        help="Özel bir marka karşılaştırma CSV dosyası yolu.",
    )
    parser.add_argument(
        "--skip-demo",
        action="store_true",
        help="demo_products.json yüklemesini atla (yalnızca marka CSV yüklemek için).",
    )
    parser.add_argument(
        "--validate-only",
        action="store_true",
        help="CSV doğrulamasını yap ve Supabase'e yazmadan çık.",
    )
    parser.add_argument(
        "--fetch-off",
        action="store_true",
        help="Küratörlü ürünlere ek olarak Open Food Facts Türkiye ürünlerini de çek.",
    )
    parser.add_argument(
        "--per-category",
        type=int,
        default=5,
        help="OFF'tan kategori başına çekilecek en fazla ürün sayısı (varsayılan: 5).",
    )
    parser.add_argument(
        "--delay-seconds",
        type=float,
        default=6.0,
        help="OFF hız sınırına uymak için kategori istekleri arası bekleme (sn).",
    )
    args = parser.parse_args()
    exit_code = asyncio.run(
        run_seed(
            include_demo=not args.skip_demo,
            include_brand_csv=args.brand_csv or args.brand_csv_path is not None,
            brand_csv_path=args.brand_csv_path,
            validate_only=args.validate_only,
            fetch_off=args.fetch_off,
            per_category=args.per_category,
            delay_seconds=args.delay_seconds,
        )
    )
    raise SystemExit(exit_code)


if __name__ == "__main__":
    main()
