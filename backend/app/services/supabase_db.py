"""Supabase PostgreSQL (PostgREST) ortak veri istemcisi.

Mimari kural (Seçenek B — Gizlilik Öncelikli):
- Kişisel kullanıcı profilleri veya sağlık bilgileri bu veritabanında
  saklanmaz; yalnızca kullanıcının cihazında yerel olarak tutulur.
- Bu istemci yalnızca ortak ürün, besin değeri, kısıtlama kataloğu ve
  doğrulanmış içerik/kural tablolarına erişir.
- `SUPABASE_SECRET_KEY` yalnızca bu sunucu modülünde kullanılır.
"""

from __future__ import annotations

from datetime import datetime, timezone
from functools import lru_cache
import logging
import re
from typing import Any

import httpx

from app.config import Settings, get_settings
from app.errors import AppError
from app.schemas.alternative import ProductGroupOut
from app.schemas.product import (
    DeclaredAllergen,
    NutritionFactsItem,
    ProductDataQuality,
    ProductQuantity,
    ProductResponse,
    ProductScores,
    ProductSourceInfo,
)
from app.schemas.restriction import RestrictionCatalogItem
from app.services.rule_engine import RESTRICTION_NAMES_TR

logger = logging.getLogger(__name__)

_VALID_RESTRICTION_CODES = frozenset(RESTRICTION_NAMES_TR.keys())
_SAFE_BARCODE_RE = re.compile(r"^\d{8,14}$")
_SAFE_CATEGORY_TAG_RE = re.compile(r"^[a-z0-9:_-]{2,80}$")
_SAFE_GROUP_KEY_RE = re.compile(r"^[a-z0-9_-]{2,64}$")
_SAFE_UUID_RE = re.compile(
    r"^[0-9a-fA-F]{8}-[0-9a-fA-F]{4}-[0-9a-fA-F]{4}-[0-9a-fA-F]{4}-[0-9a-fA-F]{12}$"
)
_VALID_SUBMISSION_STATUSES = frozenset({"pending", "approved", "rejected"})


class SupabaseDatabaseClient:
    """Ortak Supabase PostgreSQL tabloları için ince HTTPS istemcisi."""

    def __init__(
        self,
        settings: Settings,
        *,
        transport: httpx.AsyncBaseTransport | None = None,
    ) -> None:
        self._base_url = settings.supabase_url.rstrip("/")
        self._secret_key = settings.supabase_secret_key.strip()
        self._timeout = settings.supabase_timeout_seconds
        self._transport = transport

    @property
    def is_configured(self) -> bool:
        return bool(self._base_url and self._secret_key)

    def _ensure_configured(self) -> None:
        if not self._base_url or not self._secret_key:
            raise AppError(
                status_code=503,
                code="DATABASE_NOT_CONFIGURED",
                message=(
                    "Supabase bağlantısı yapılandırılmamış. "
                    "`backend/.env` dosyasını kontrol edin."
                ),
            )

    def _headers(self, *, prefer: str | None = None) -> dict[str, str]:
        headers = {
            "apikey": self._secret_key,
            "Accept": "application/json",
            "Content-Type": "application/json",
        }
        # Yeni `sb_secret_...` anahtarları JWT değildir; `Authorization: Bearer`
        # içinde gönderildiğinde PostgREST 401 döndürür. Bearer başlığı yalnızca
        # eski JWT (`service_role`, `eyJ...`) anahtarlarında eklenir.
        if not self._secret_key.startswith("sb_secret_"):
            headers["Authorization"] = f"Bearer {self._secret_key}"
        if prefer:
            headers["Prefer"] = prefer
        return headers

    async def _request(
        self,
        method: str,
        path: str,
        *,
        params: dict[str, str] | None = None,
        json_body: Any = None,
        prefer: str | None = None,
    ) -> httpx.Response:
        self._ensure_configured()
        url = f"{self._base_url}{path}"
        try:
            async with httpx.AsyncClient(
                timeout=self._timeout,
                transport=self._transport,
            ) as client:
                response = await client.request(
                    method,
                    url,
                    headers=self._headers(prefer=prefer),
                    params=params,
                    json=json_body,
                )
        except httpx.TimeoutException as exc:
            raise AppError(
                status_code=503,
                code="DATABASE_TIMEOUT",
                message="Veritabanı zamanında yanıt vermedi. Lütfen tekrar deneyin.",
            ) from exc
        except httpx.HTTPError as exc:
            raise AppError(
                status_code=503,
                code="DATABASE_UNAVAILABLE",
                message="Veritabanına şu an ulaşılamıyor.",
            ) from exc

        if response.status_code >= 400:
            detail_code = ""
            detail_msg = ""
            try:
                err_json = response.json()
                if isinstance(err_json, dict):
                    detail_code = str(err_json.get("code") or "")
                    detail_msg = str(
                        err_json.get("message")
                        or err_json.get("error_description")
                        or err_json.get("error")
                        or ""
                    )
            except ValueError:
                detail_msg = response.text.strip()[:200]

            logger.warning(
                "Supabase isteği başarısız oldu (HTTP %s, code=%s): %s",
                response.status_code,
                detail_code or "-",
                detail_msg or "-",
            )

            if detail_code == "PGRST205" or response.status_code == 404:
                raise AppError(
                    status_code=503,
                    code="SCHEMA_NOT_MIGRATED",
                    message=(
                        "Veritabanı tabloları henüz oluşturulmamış. "
                        "`database/migrations/001_initial_schema.sql` dosyasını "
                        "Supabase SQL Editor'de çalıştırın."
                    ),
                )

            if response.status_code in (401, 403):
                raise AppError(
                    status_code=502,
                    code="DATABASE_AUTH_ERROR",
                    message=(
                        f"Supabase yetki hatası (HTTP {response.status_code}). "
                        "`backend/.env` içindeki `SUPABASE_SECRET_KEY` değerini kontrol edin."
                    ),
                )

            if detail_code == "42P10":
                raise AppError(
                    status_code=503,
                    code="SCHEMA_CONSTRAINT_MISSING",
                    message=(
                        "Eski şemadan kalan `products.barcode` UNIQUE kısıtlaması eksik. "
                        "Supabase SQL Editor'de `ALTER TABLE public.products ADD CONSTRAINT "
                        "products_barcode_key UNIQUE (barcode);` komutunu çalıştırın."
                    ),
                )

            suffix_parts = [f"HTTP {response.status_code}"]
            if detail_code:
                suffix_parts.append(detail_code)
            suffix = " · ".join(suffix_parts)
            detail_part = f": {detail_msg}" if detail_msg else ""
            raise AppError(
                status_code=502,
                code="DATABASE_ERROR",
                message=f"Veritabanı işlemi başarısız oldu ({suffix}{detail_part}).",
            )

        return response

    async def list_restrictions(self) -> list[RestrictionCatalogItem]:
        response = await self._request(
            "GET",
            "/rest/v1/restrictions",
            params={
                "select": "code,name_tr,group_type,default_kind,is_major_allergen",
                "order": "is_major_allergen.desc,name_tr.asc",
            },
        )
        rows = response.json()
        return [RestrictionCatalogItem.model_validate(row) for row in rows]

    async def get_product_by_barcode(self, barcode: str) -> ProductResponse | None:
        """Barkoda göre ortak ürün, besin değerleri ve alerjen beyanlarını getirir."""
        if not _SAFE_BARCODE_RE.fullmatch(barcode):
            return None
        response = await self._request(
            "GET",
            "/rest/v1/products",
            params={
                "barcode": f"eq.{barcode}",
                "select": "*,nutrition_facts(*),product_allergen_declarations(*)",
                "limit": "1",
            },
        )
        rows = response.json()
        if not isinstance(rows, list) or not rows:
            return None
        return _row_to_product_response(rows[0])

    async def list_products_by_categories(
        self,
        category_tags: list[str],
        *,
        limit: int = 100,
    ) -> list[ProductResponse]:
        """Verilen kategori etiketlerinden birine uyan ortak ürünleri getirir."""
        cleaned_tags = [
            t.strip().lower()
            for t in category_tags
            if t and _SAFE_CATEGORY_TAG_RE.fullmatch(t.strip().lower())
        ]
        if not cleaned_tags:
            return []

        if len(cleaned_tags) == 1:
            cat_filter = f"eq.{cleaned_tags[0]}"
        else:
            joined = ",".join(cleaned_tags)
            cat_filter = f"in.({joined})"

        response = await self._request(
            "GET",
            "/rest/v1/products",
            params={
                "category_tag": cat_filter,
                "source": "in.(off,curated)",
                "select": "*,nutrition_facts(*),product_allergen_declarations(*)",
                "limit": str(limit),
            },
        )
        rows = response.json()
        if not isinstance(rows, list):
            return []
        return [_row_to_product_response(row) for row in rows if isinstance(row, dict)]

    async def list_product_groups(self) -> list[ProductGroupOut]:
        """Marka bazlı ürün karşılaştırma gruplarını getirir (`product_groups`)."""
        response = await self._request(
            "GET",
            "/rest/v1/product_groups",
            params={
                "select": "key,name_tr,parent_category_tag,expected_unit,target_pack_value,pack_tolerance_pct",
                "order": "name_tr.asc",
            },
        )
        rows = response.json()
        if not isinstance(rows, list):
            return []
        return [
            ProductGroupOut.model_validate(row)
            for row in rows
            if isinstance(row, dict)
        ]

    async def upsert_product_group(self, group: ProductGroupOut) -> ProductGroupOut:
        """Bir marka karşılaştırma grubunu Supabase'e ekler/günceller."""
        if not _SAFE_GROUP_KEY_RE.fullmatch(group.key):
            raise AppError(
                status_code=400,
                code="INVALID_GROUP_KEY",
                message="Geçersiz ürün grubu anahtarı.",
            )
        await self._request(
            "POST",
            "/rest/v1/product_groups",
            params={"on_conflict": "key"},
            json_body=group.model_dump(),
            prefer="resolution=merge-duplicates,return=minimal",
        )
        return group

    async def list_products_by_group(
        self,
        group_key: str,
        *,
        limit: int = 100,
    ) -> list[ProductResponse]:
        """Aynı marka karşılaştırma grubundaki ortak ürünleri getirir."""
        cleaned = group_key.strip().lower()
        if not _SAFE_GROUP_KEY_RE.fullmatch(cleaned):
            return []
        response = await self._request(
            "GET",
            "/rest/v1/products",
            params={
                "product_group_key": f"eq.{cleaned}",
                "source": "in.(off,curated)",
                "select": "*,nutrition_facts(*),product_allergen_declarations(*)",
                "limit": str(limit),
            },
        )
        rows = response.json()
        if not isinstance(rows, list):
            return []
        return [_row_to_product_response(row) for row in rows if isinstance(row, dict)]

    async def upsert_product(self, product: ProductResponse) -> ProductResponse:
        """Ürünü, besin değerlerini ve alerjen beyanlarını Supabase'e kaydeder/günceller."""
        db_source = "curated" if product.source.type == "curated" else "off"
        quantity_unit = (
            product.quantity.unit
            if product.quantity and product.quantity.unit in ("g", "ml")
            else None
        )
        quantity_value = (
            product.quantity.value if product.quantity and quantity_unit else None
        )
        nova_group = (
            product.scores.nova_group
            if product.scores
            and product.scores.nova_group is not None
            and 1 <= product.scores.nova_group <= 4
            else None
        )

        product_payload: dict[str, Any] = {
            "barcode": product.barcode,
            "name": product.name,
            "brand": product.brand,
            "category_tag": product.category_tag,
            "quantity_value": quantity_value,
            "quantity_unit": quantity_unit,
            "ingredients_text": product.ingredients_text,
            "ingredients_lang": product.ingredients_lang,
            "nutriscore_grade": (
                product.scores.nutriscore_grade if product.scores else None
            ),
            "nova_group": nova_group,
            "source": db_source,
            "ingredient_data_quality": product.data_quality.ingredients,
            "nutrition_data_quality": product.data_quality.nutrition,
            "verification": product.source.verification,
            "source_meta": {
                "url": product.source.url,
                "last_modified": product.source.last_modified,
                "attribution": product.source.attribution,
                "issues": product.data_quality.issues,
                "quantity_raw": product.quantity.raw if product.quantity else None,
                "product_group_key": product.product_group_key,
            },
            "fetched_at": datetime.now(timezone.utc).isoformat().replace("+00:00", "Z"),
        }
        if product.product_group_key and _SAFE_GROUP_KEY_RE.fullmatch(
            product.product_group_key
        ):
            product_payload["product_group_key"] = product.product_group_key

        try:
            prod_resp = await self._request(
                "POST",
                "/rest/v1/products",
                params={"on_conflict": "barcode"},
                json_body=product_payload,
                prefer="resolution=merge-duplicates,return=representation",
            )
        except AppError as exc:
            # 002_product_groups.sql henüz uygulanmadıysa product_group_key sütunu olmadan tekrar dene
            if "product_group_key" in product_payload and exc.code == "DATABASE_ERROR":
                logger.warning(
                    "products.product_group_key sütunu bulunamadı (002_product_groups.sql "
                    "henüz çalıştırılmamış olabilir); sütunsuz kaydediliyor."
                )
                fallback_payload = dict(product_payload)
                fallback_payload.pop("product_group_key", None)
                prod_resp = await self._request(
                    "POST",
                    "/rest/v1/products",
                    params={"on_conflict": "barcode"},
                    json_body=fallback_payload,
                    prefer="resolution=merge-duplicates,return=representation",
                )
            else:
                raise
        saved_rows = prod_resp.json()
        if not isinstance(saved_rows, list) or not saved_rows:
            return product
        product_id = saved_rows[0].get("id")
        if not product_id:
            return product

        if product.nutrition:
            nutrition_rows = [
                {
                    "product_id": product_id,
                    "basis": item.basis,
                    "energy_kcal": item.energy_kcal,
                    "fat_g": item.fat_g,
                    "saturated_fat_g": item.saturated_fat_g,
                    "carbohydrates_g": item.carbohydrates_g,
                    "sugars_g": item.sugars_g,
                    "fiber_g": item.fiber_g,
                    "protein_g": item.protein_g,
                    "salt_g": item.salt_g,
                    "source": (
                        "curated" if db_source == "curated" else "open_food_facts"
                    ),
                }
                for item in product.nutrition
            ]
            await self._request(
                "POST",
                "/rest/v1/nutrition_facts",
                params={"on_conflict": "product_id,basis"},
                json_body=nutrition_rows,
                prefer="resolution=merge-duplicates,return=minimal",
            )

        valid_allergens = [
            {
                "product_id": product_id,
                "restriction_code": decl.code,
                "type": decl.type,
                "source": (
                    decl.source
                    if decl.source in ("off_tags", "label_text", "curated")
                    else "curated"
                ),
            }
            for decl in product.declared_allergens
            if decl.code in _VALID_RESTRICTION_CODES
        ]
        if valid_allergens:
            await self._request(
                "POST",
                "/rest/v1/product_allergen_declarations",
                params={"on_conflict": "product_id,restriction_code,type,source"},
                json_body=valid_allergens,
                prefer="resolution=merge-duplicates,return=minimal",
            )

        return product

    # ------------------------------------------------------------------
    # Faz 1: Eksik ürün moderasyon kuyruğu (`product_submissions`)
    # ------------------------------------------------------------------

    async def create_product_submission(
        self,
        *,
        submission_id: str,
        barcode: str,
        payload_json: dict[str, Any],
        ai_precheck_json: dict[str, Any],
        submitted_at: str,
    ) -> dict[str, Any]:
        """Yeni bir kullanıcı ürün önerisini `pending` olarak Supabase'e ekler."""
        if not _SAFE_BARCODE_RE.fullmatch(barcode):
            raise AppError(
                status_code=400,
                code="INVALID_BARCODE",
                message="Geçersiz barkod biçimi.",
            )
        row = {
            "id": submission_id,
            "barcode": barcode,
            "status": "pending",
            "payload_json": payload_json,
            "ai_precheck_json": ai_precheck_json,
            "submitted_at": submitted_at,
        }
        response = await self._request(
            "POST",
            "/rest/v1/product_submissions",
            json_body=row,
            prefer="return=representation",
        )
        data = response.json()
        if isinstance(data, list) and data and isinstance(data[0], dict):
            return data[0]
        return row

    async def list_product_submissions(
        self,
        *,
        status: str | None = "pending",
        limit: int = 50,
    ) -> list[dict[str, Any]]:
        """Moderasyon kuyruğundaki gönderimleri listeler."""
        params: dict[str, str] = {
            "select": "id,barcode,status,payload_json,ai_precheck_json,reviewer_note,submitted_at,reviewed_at",
            "order": "submitted_at.desc",
            "limit": str(max(1, min(limit, 200))),
        }
        if status:
            cleaned = status.strip().lower()
            if cleaned not in _VALID_SUBMISSION_STATUSES:
                raise AppError(
                    status_code=400,
                    code="INVALID_SUBMISSION_STATUS",
                    message="Geçersiz moderasyon durumu (pending, approved, rejected).",
                )
            params["status"] = f"eq.{cleaned}"

        response = await self._request(
            "GET",
            "/rest/v1/product_submissions",
            params=params,
        )
        rows = response.json()
        if not isinstance(rows, list):
            return []
        return [r for r in rows if isinstance(r, dict)]

    async def get_product_submission(self, submission_id: str) -> dict[str, Any] | None:
        cleaned = submission_id.strip()
        if not _SAFE_UUID_RE.fullmatch(cleaned):
            return None
        response = await self._request(
            "GET",
            "/rest/v1/product_submissions",
            params={
                "select": "id,barcode,status,payload_json,ai_precheck_json,reviewer_note,submitted_at,reviewed_at",
                "id": f"eq.{cleaned}",
                "limit": "1",
            },
        )
        rows = response.json()
        if not isinstance(rows, list) or not rows or not isinstance(rows[0], dict):
            return None
        return rows[0]

    async def update_product_submission_status(
        self,
        *,
        submission_id: str,
        status: str,
        reviewer_note: str | None,
        reviewed_at: str,
    ) -> dict[str, Any] | None:
        cleaned = submission_id.strip()
        if not _SAFE_UUID_RE.fullmatch(cleaned):
            return None
        if status not in _VALID_SUBMISSION_STATUSES:
            raise AppError(
                status_code=400,
                code="INVALID_SUBMISSION_STATUS",
                message="Geçersiz moderasyon durumu.",
            )
        response = await self._request(
            "PATCH",
            "/rest/v1/product_submissions",
            params={"id": f"eq.{cleaned}"},
            json_body={
                "status": status,
                "reviewer_note": reviewer_note,
                "reviewed_at": reviewed_at,
            },
            prefer="return=representation",
        )
        rows = response.json()
        if not isinstance(rows, list) or not rows or not isinstance(rows[0], dict):
            return None
        return rows[0]

    # ------------------------------------------------------------------
    # Faz 4: Abonelik hakları, haftalık kota ve RevenueCat webhook kayıtları
    # (Gizlilik kuralı: Kişisel sağlık/alerji verisi ASLA saklanmaz)
    # ------------------------------------------------------------------

    async def get_user_entitlement(self, user_id: str) -> dict[str, Any] | None:
        cleaned = user_id.strip().lower()
        if not _SAFE_UUID_RE.fullmatch(cleaned):
            return None
        response = await self._request(
            "GET",
            "/rest/v1/user_entitlements",
            params={
                "select": "*",
                "user_id": f"eq.{cleaned}",
                "limit": "1",
            },
        )
        rows = response.json()
        if not isinstance(rows, list) or not rows or not isinstance(rows[0], dict):
            return None
        return rows[0]

    async def upsert_user_entitlement(self, row: dict[str, Any]) -> dict[str, Any]:
        user_id = str(row.get("user_id") or "").strip().lower()
        if not _SAFE_UUID_RE.fullmatch(user_id):
            raise AppError(
                status_code=400,
                code="INVALID_USER_ID",
                message="Geçersiz kullanıcı kimliği.",
            )
        payload = dict(row)
        payload["user_id"] = user_id
        payload["updated_at"] = (
            datetime.now(timezone.utc).isoformat().replace("+00:00", "Z")
        )
        response = await self._request(
            "POST",
            "/rest/v1/user_entitlements",
            params={"on_conflict": "user_id"},
            json_body=payload,
            prefer="resolution=merge-duplicates,return=representation",
        )
        rows = response.json()
        if isinstance(rows, list) and rows and isinstance(rows[0], dict):
            return rows[0]
        return payload

    async def get_weekly_usage(
        self,
        *,
        subject_key: str,
        week_key: str,
    ) -> dict[str, Any] | None:
        response = await self._request(
            "GET",
            "/rest/v1/weekly_usage",
            params={
                "select": "subject_key,week_key,vision_ocr_count,compare_count,total_smart_count,updated_at",
                "subject_key": f"eq.{subject_key}",
                "week_key": f"eq.{week_key}",
                "limit": "1",
            },
        )
        rows = response.json()
        if not isinstance(rows, list) or not rows or not isinstance(rows[0], dict):
            return None
        return rows[0]

    async def increment_weekly_usage(
        self,
        *,
        subject_key: str,
        week_key: str,
        feature: str,
    ) -> dict[str, int]:
        """Önce atomik RPC'yi dener; migrasyon fonksiyonu yoksa upsert yedeğine düşer."""
        try:
            resp = await self._request(
                "POST",
                "/rest/v1/rpc/increment_weekly_usage",
                json_body={
                    "p_subject_key": subject_key,
                    "p_week_key": week_key,
                    "p_feature": feature,
                },
            )
            data = resp.json()
            row = data[0] if isinstance(data, list) and data else data
            if isinstance(row, dict):
                return {
                    "vision_ocr_count": int(row.get("vision_ocr_count", 0)),
                    "compare_count": int(row.get("compare_count", 0)),
                    "total_smart_count": int(row.get("total_smart_count", 0)),
                }
        except AppError:
            logger.debug(
                "increment_weekly_usage RPC kullanılamadı; REST upsert yedeği çalışıyor."
            )

        existing = await self.get_weekly_usage(
            subject_key=subject_key,
            week_key=week_key,
        )
        ocr_count = int((existing or {}).get("vision_ocr_count", 0))
        cmp_count = int((existing or {}).get("compare_count", 0))
        total_count = int((existing or {}).get("total_smart_count", 0))
        if feature == "vision_ocr":
            ocr_count += 1
        elif feature == "compare":
            cmp_count += 1
        total_count += 1

        await self._request(
            "POST",
            "/rest/v1/weekly_usage",
            params={"on_conflict": "subject_key,week_key"},
            json_body={
                "subject_key": subject_key,
                "week_key": week_key,
                "vision_ocr_count": ocr_count,
                "compare_count": cmp_count,
                "total_smart_count": total_count,
                "updated_at": datetime.now(timezone.utc)
                .isoformat()
                .replace("+00:00", "Z"),
            },
            prefer="resolution=merge-duplicates,return=minimal",
        )
        return {
            "vision_ocr_count": ocr_count,
            "compare_count": cmp_count,
            "total_smart_count": total_count,
        }

    async def record_revenuecat_webhook_event(
        self,
        *,
        event_id: str,
        event_type: str,
        app_user_id: str,
    ) -> bool:
        """Olay yeni ise True, daha önce işlenmişse False döner."""
        existing_resp = await self._request(
            "GET",
            "/rest/v1/revenuecat_webhook_events",
            params={
                "select": "event_id",
                "event_id": f"eq.{event_id}",
                "limit": "1",
            },
        )
        existing_rows = existing_resp.json()
        if isinstance(existing_rows, list) and existing_rows:
            return False

        await self._request(
            "POST",
            "/rest/v1/revenuecat_webhook_events",
            params={"on_conflict": "event_id"},
            json_body={
                "event_id": event_id,
                "event_type": event_type,
                "app_user_id": app_user_id,
                "received_at": datetime.now(timezone.utc)
                .isoformat()
                .replace("+00:00", "Z"),
            },
            prefer="resolution=ignore-duplicates,return=minimal",
        )
        return True

    async def delete_user_entitlement_and_usage(self, user_id: str) -> bool:
        """Hesap silmede kullanıcının tüm abonelik ve haftalık kota satırlarını siler."""
        cleaned = user_id.strip().lower()
        if not _SAFE_UUID_RE.fullmatch(cleaned):
            return False
        await self._request(
            "DELETE",
            "/rest/v1/weekly_usage",
            params={"subject_key": f"eq.user:{cleaned}"},
            prefer="return=minimal",
        )
        await self._request(
            "DELETE",
            "/rest/v1/user_entitlements",
            params={"user_id": f"eq.{cleaned}"},
            prefer="return=minimal",
        )
        return True


def _float_or_none(value: Any) -> float | None:
    if value is None:
        return None
    try:
        return float(value)
    except (TypeError, ValueError):
        return None


def _row_to_product_response(row: dict[str, Any]) -> ProductResponse:
    source_meta = row.get("source_meta")
    meta = source_meta if isinstance(source_meta, dict) else {}

    q_val = _float_or_none(row.get("quantity_value"))
    q_unit = row.get("quantity_unit")
    q_raw = meta.get("quantity_raw")
    quantity = (
        ProductQuantity(
            value=q_val,
            unit=q_unit,
            raw=q_raw
            or (
                f"{q_val:g} {q_unit}"
                if q_val is not None and q_unit
                else None
            ),
        )
        if (q_val is not None or q_unit or q_raw)
        else None
    )

    raw_nutrition = row.get("nutrition_facts")
    nutrition_items: list[NutritionFactsItem] = []
    if isinstance(raw_nutrition, list):
        for n_row in raw_nutrition:
            if not isinstance(n_row, dict):
                continue
            basis = n_row.get("basis")
            if basis not in ("per_100g", "per_100ml", "per_serving"):
                continue
            nutrition_items.append(
                NutritionFactsItem(
                    basis=basis,
                    energy_kcal=_float_or_none(n_row.get("energy_kcal")),
                    fat_g=_float_or_none(n_row.get("fat_g")),
                    saturated_fat_g=_float_or_none(n_row.get("saturated_fat_g")),
                    carbohydrates_g=_float_or_none(n_row.get("carbohydrates_g")),
                    sugars_g=_float_or_none(n_row.get("sugars_g")),
                    fiber_g=_float_or_none(n_row.get("fiber_g")),
                    protein_g=_float_or_none(n_row.get("protein_g")),
                    salt_g=_float_or_none(n_row.get("salt_g")),
                )
            )

    raw_allergens = row.get("product_allergen_declarations")
    declared_allergens: list[DeclaredAllergen] = []
    if isinstance(raw_allergens, list):
        for a_row in raw_allergens:
            if not isinstance(a_row, dict):
                continue
            code = str(a_row.get("restriction_code") or "")
            a_type = a_row.get("type")
            if not code or a_type not in ("contains", "traces"):
                continue
            declared_allergens.append(
                DeclaredAllergen(
                    code=code,
                    label_tr=RESTRICTION_NAMES_TR.get(code, code),
                    type=a_type,
                    source=str(a_row.get("source") or "curated"),
                )
            )

    db_source = str(row.get("source") or "off")
    verification = (
        "curated" if row.get("verification") == "curated" else "unverified"
    )
    scores_grade = row.get("nutriscore_grade")
    scores_nova = row.get("nova_group")
    scores = (
        ProductScores(
            nutriscore_grade=str(scores_grade).upper() if scores_grade else None,
            nova_group=int(scores_nova) if scores_nova is not None else None,
            source="curated" if db_source == "curated" else "open_food_facts",
        )
        if (scores_grade or scores_nova is not None)
        else None
    )

    raw_issues = meta.get("issues")
    issues = [str(i) for i in raw_issues] if isinstance(raw_issues, list) else []

    if db_source == "curated":
        source_info = ProductSourceInfo(
            type="curated",
            label_tr="FoodWise Doğrulanmış Katalog",
            verification=verification,
            url=meta.get("url"),
            last_modified=meta.get("last_modified") or row.get("fetched_at"),
            attribution=str(
                meta.get("attribution")
                or "FoodWise ortak ürün ve besin kataloğundan sağlanmıştır."
            ),
        )
    else:
        source_info = ProductSourceInfo(
            type="open_food_facts",
            label_tr="Open Food Facts",
            verification=verification,
            url=meta.get("url")
            or f"https://world.openfoodfacts.org/product/{row.get('barcode', '')}",
            last_modified=meta.get("last_modified") or row.get("fetched_at"),
            attribution=str(
                meta.get("attribution")
                or "Veriler Open Food Facts katkıcılarına aittir (ODbL)."
            ),
        )

    return ProductResponse(
        barcode=str(row.get("barcode") or ""),
        name=str(row.get("name") or "İsimsiz Ürün"),
        brand=row.get("brand"),
        category_tag=row.get("category_tag"),
        product_group_key=row.get("product_group_key")
        or meta.get("product_group_key"),
        quantity=quantity,
        ingredients_text=row.get("ingredients_text"),
        ingredients_lang=row.get("ingredients_lang"),
        declared_allergens=declared_allergens,
        nutrition=nutrition_items,
        scores=scores,
        data_quality=ProductDataQuality(
            ingredients=row.get("ingredient_data_quality") or "insufficient",
            nutrition=row.get("nutrition_data_quality") or "insufficient",
            issues=issues,
        ),
        source=source_info,
        cached=True,
    )


@lru_cache
def get_supabase_db() -> SupabaseDatabaseClient:
    return SupabaseDatabaseClient(get_settings())
