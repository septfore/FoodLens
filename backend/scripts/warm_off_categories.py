"""Sık taranan ürün kategorilerini Open Food Facts'ten önden ısıtıp Supabase'e önbellekler.

Bu betik sayesinde kullanıcılar popüler kategorilerde (yer fıstığı ezmesi, yoğurt,
çikolata, cips, tahin vb.) canlı OFF gecikmesine takılmadan doğrudan Supabase'ten
~100 ms içinde tam verili alternatiflere ulaşır.

Kullanım (PowerShell):
    cd c:\\Projects\\FoodLens\\backend

    # Tek bir kategoriyi ısıt (ör. yer fıstığı ezmesi):
    .\\.venv\\Scripts\\python -m scripts.warm_off_categories --categories en:peanut-butters

    # Varsayılan temel Türk market kategorilerini ısıt:
    .\\.venv\\Scripts\\python -m scripts.warm_off_categories

    # Supabase'e yazmadan sadece OFF sorgu sonucunu önizle:
    .\\.venv\\Scripts\\python -m scripts.warm_off_categories --categories en:peanut-butters --dry-run

Politika uyumu:
- Her istekte tanımlayıcı `User-Agent` ve anonim `/api/v2/search` için izinli
  standart parametreler kullanılır; içindekiler ve besin tablosu tam ürünler
  filtre edilip kanonik kategori etiketiyle kaydedilir.
- İstekler arasında kibar bekleme (`--delay-seconds`, varsayılan 6.0 sn) uygulanır.
- Küratörlü (`curated`) ürün kayıtları asla ezilmez.
"""

from __future__ import annotations

import argparse
import asyncio
import sys
from pathlib import Path

_BACKEND_ROOT = Path(__file__).resolve().parents[1]
if str(_BACKEND_ROOT) not in sys.path:
    sys.path.insert(0, str(_BACKEND_ROOT))

from app.config import get_settings
from app.services.off_client import OpenFoodFactsClient
from app.services.product_store import ProductCatalogStore
from app.services.supabase_db import get_supabase_db

DEFAULT_WARMUP_CATEGORIES: tuple[str, ...] = (
    "en:peanut-butters",
    "en:hazelnut-spreads",
    "en:chocolate-spreads",
    "en:tahini",
    "en:jams",
    "en:honeys",
    "en:yogurts",
    "en:kefirs",
    "en:ayran",
    "en:cheeses",
    "en:milks",
    "en:chocolate-milks",
    "en:plant-based-milk-substitutes",
    "en:dark-chocolates",
    "en:milk-chocolates",
    "en:biscuits",
    "en:wafers",
    "en:crackers",
    "en:potato-chips",
    "en:corn-chips",
    "en:protein-bars",
    "en:cereal-bars",
    "en:breakfast-cereals",
    "en:pastas",
    "en:fruit-juices",
    "en:iced-teas",
    "en:ketchup",
    "en:mayonnaises",
)


async def warm_categories(
    *,
    categories: list[str],
    per_category: int,
    delay_seconds: float,
    timeout_seconds: float,
    dry_run: bool,
) -> int:
    settings = get_settings().model_copy(
        update={
            "off_live_category_search_enabled": True,
            "off_search_timeout_seconds": timeout_seconds,
            "off_search_max_requests_per_minute": 0,
        }
    )
    off_client = OpenFoodFactsClient(settings)
    db = None if dry_run else get_supabase_db()
    store = ProductCatalogStore(supabase_db=db, include_brand_csv=True)

    if not dry_run and (db is None or not db.is_configured):
        print(
            "[UYARI] Supabase .env ayarları eksik; yalnızca yerel önizleme yapılacak.",
            file=sys.stderr,
        )

    total_written = 0
    for idx, tag in enumerate(categories):
        if idx > 0 and delay_seconds > 0:
            await asyncio.sleep(delay_seconds)

        tr_res = await off_client.search_by_category_detailed(
            tag,
            limit=per_category,
            country="turkey",
            timeout_override=timeout_seconds,
            is_warmup=True,
            bypass_cache=True,
        )
        items = list(tr_res.products)
        source_region = "turkey"

        if len(items) < 3 and tr_res.status == "ok":
            if delay_seconds > 0:
                await asyncio.sleep(delay_seconds)
            global_res = await off_client.search_by_category_detailed(
                tag,
                limit=per_category,
                country="",
                timeout_override=timeout_seconds,
                is_warmup=True,
                bypass_cache=True,
            )
            seen = {p.barcode for p in items}
            for prod in global_res.products:
                if prod.barcode not in seen:
                    items.append(prod)
                    seen.add(prod.barcode)
                    if len(items) >= per_category:
                        break
            if global_res.products:
                source_region = "turkey+global" if tr_res.products else "global"

        written = 0
        if items and not dry_run:
            written = await store.cache_off_products(items, max_remote_writes=per_category)
            total_written += written

        print(
            f"[{idx + 1}/{len(categories)}] {tag:<34} "
            f"status={tr_res.status:<12} region={source_region:<13} "
            f"usable={len(items):<2} saved={written:<2} "
            f"latency_ms={tr_res.latency_ms}"
        )

    print(f"\nTamamlandı. Supabase'e yazılan yeni ürün sayısı: {total_written}")
    return total_written


def main() -> None:
    parser = argparse.ArgumentParser(
        description="Open Food Facts kategorilerini önden ısıtıp Supabase'e önbellekler."
    )
    parser.add_argument(
        "--categories",
        nargs="+",
        default=list(DEFAULT_WARMUP_CATEGORIES),
        help="Isıtılacak OFF kategori etiketleri (ör. en:peanut-butters en:yogurts).",
    )
    parser.add_argument(
        "--per-category",
        type=int,
        default=10,
        help="Kategori başına en fazla çekilecek tam ürün sayısı (varsayılan: 10).",
    )
    parser.add_argument(
        "--delay-seconds",
        type=float,
        default=6.0,
        help="OFF istekleri arasındaki kibar bekleme süresi (varsayılan: 6.0 sn).",
    )
    parser.add_argument(
        "--timeout-seconds",
        type=float,
        default=20.0,
        help="Her OFF arama çağrısı için zaman aşımı (varsayılan: 20.0 sn).",
    )
    parser.add_argument(
        "--dry-run",
        action="store_true",
        help="Supabase'e yazmadan yalnızca sonuçları ekrana basar.",
    )
    args = parser.parse_args()

    asyncio.run(
        warm_categories(
            categories=args.categories,
            per_category=max(1, min(args.per_category, 20)),
            delay_seconds=max(0.0, args.delay_seconds),
            timeout_seconds=max(5.0, args.timeout_seconds),
            dry_run=args.dry_run,
        )
    )


if __name__ == "__main__":
    main()
