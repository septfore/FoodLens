"""Eksik ürün moderasyon kuyruğu deposu (`SubmissionStore`) ve ürün dönüştürücüsü."""

from __future__ import annotations

from datetime import datetime, timezone
from functools import lru_cache
import logging
from typing import Any
import uuid

from app.errors import AppError
from app.schemas.alternative import ProductContributionRequest
from app.schemas.product import (
    NutritionBasis,
    NutritionFactsItem,
    ProductQuantity,
    ProductResponse,
    ProductScores,
    ProductSourceInfo,
)
from app.schemas.submission import (
    ProductSubmissionOut,
    SubmissionPrecheckOut,
    SubmissionStatus,
)
from app.services.product_store import compute_product_data_quality
from app.services.supabase_db import SupabaseDatabaseClient, get_supabase_db

logger = logging.getLogger(__name__)


def build_product_from_contribution(
    *,
    cleaned_barcode: str,
    body: ProductContributionRequest,
    approved_curated: bool,
) -> ProductResponse:
    """`ProductContributionRequest` girdisinden standart `ProductResponse` üretir.

    - `approved_curated=False`: Kullanıcının kendi cihazındaki anlık önizleme içindir
      (`source.type="user_label"`, `verification="unverified"`).
    - `approved_curated=True`: Yönetici onayından sonra ortak `products` tablosuna
      alınan doğrulanmış kayıttır (`source.type="curated"`, `verification="curated"`).
    """
    basis: NutritionBasis = "per_100ml" if body.quantity_unit == "ml" else "per_100g"
    has_any_nutrition = any(
        val is not None
        for val in (
            body.energy_kcal,
            body.fat_g,
            body.saturated_fat_g,
            body.carbohydrates_g,
            body.sugars_g,
            body.fiber_g,
            body.protein_g,
            body.salt_g,
        )
    )
    nutrition_list = (
        [
            NutritionFactsItem(
                basis=basis,
                energy_kcal=body.energy_kcal,
                fat_g=body.fat_g,
                saturated_fat_g=body.saturated_fat_g,
                carbohydrates_g=body.carbohydrates_g,
                sugars_g=body.sugars_g,
                fiber_g=body.fiber_g,
                protein_g=body.protein_g,
                salt_g=body.salt_g,
            )
        ]
        if has_any_nutrition
        else []
    )

    quantity = ProductQuantity(
        value=body.quantity_value,
        unit=body.quantity_unit,
        raw=(
            f"{body.quantity_value:g} {body.quantity_unit}"
            if body.quantity_value is not None
            else body.quantity_unit
        ),
    )
    quality = compute_product_data_quality(
        ingredients_text=body.ingredients_text,
        nutrition=nutrition_list,
        quantity=quantity,
    )
    scores = (
        ProductScores(
            nutriscore_grade=body.nutriscore_grade,
            nova_group=body.nova_group,
            source="curated" if approved_curated else "user_submission",
        )
        if (body.nutriscore_grade is not None or body.nova_group is not None)
        else None
    )

    now_utc = datetime.now(timezone.utc).isoformat().replace("+00:00", "Z")
    source_info = (
        ProductSourceInfo(
            type="curated",
            label_tr="FoodWise Doğrulanmış Katalog",
            verification="curated",
            last_modified=now_utc,
            attribution="Moderasyon onayıyla ortak kataloğa eklenen ürün ve besin verisi.",
        )
        if approved_curated
        else ProductSourceInfo(
            type="user_label",
            label_tr="Kullanıcı Önerisi (İnceleme Bekliyor)",
            verification="unverified",
            last_modified=now_utc,
            attribution="İnceleme kuyruğuna alınan kullanıcı önerisi (henüz onaylanmadı).",
        )
    )

    return ProductResponse(
        barcode=cleaned_barcode,
        name=body.name.strip(),
        brand=body.brand.strip() if body.brand and body.brand.strip() else None,
        category_tag=body.category_tag.strip().lower(),
        product_group_key=body.product_group_key,
        quantity=quantity,
        ingredients_text=body.ingredients_text.strip(),
        ingredients_lang=body.ingredients_lang,
        declared_allergens=[],
        nutrition=nutrition_list,
        scores=scores,
        data_quality=quality,
        source=source_info,
        cached=False,
    )


def _row_to_submission(row: dict[str, Any]) -> ProductSubmissionOut | None:
    try:
        raw_payload = row.get("payload_json")
        raw_precheck = row.get("ai_precheck_json") or {}
        if not isinstance(raw_payload, dict):
            return None
        return ProductSubmissionOut(
            id=str(row["id"]),
            barcode=str(row["barcode"]),
            status=str(row.get("status") or "pending"),  # type: ignore[arg-type]
            payload=ProductContributionRequest.model_validate(raw_payload),
            precheck=SubmissionPrecheckOut.model_validate(raw_precheck),
            reviewer_note=row.get("reviewer_note"),
            submitted_at=str(row.get("submitted_at") or ""),
            reviewed_at=(
                str(row["reviewed_at"]) if row.get("reviewed_at") else None
            ),
        )
    except Exception as exc:  # noqa: BLE001
        logger.warning("Moderasyon satırı ayrıştırılamadı: %s", exc)
        return None


class SubmissionStore:
    """Supabase `product_submissions` + yerel bellek yedeğiyle moderasyon deposu."""

    def __init__(self, *, supabase_db: SupabaseDatabaseClient | None = None) -> None:
        self._db = supabase_db
        self._local: dict[str, ProductSubmissionOut] = {}

    async def create(
        self,
        *,
        cleaned_barcode: str,
        payload: ProductContributionRequest,
        precheck: SubmissionPrecheckOut,
    ) -> tuple[ProductSubmissionOut, bool]:
        submission_id = str(uuid.uuid4())
        now_utc = datetime.now(timezone.utc).isoformat().replace("+00:00", "Z")
        normalized_payload = payload.model_copy(update={"barcode": cleaned_barcode})
        submission = ProductSubmissionOut(
            id=submission_id,
            barcode=cleaned_barcode,
            status="pending",
            payload=normalized_payload,
            precheck=precheck,
            reviewer_note=None,
            submitted_at=now_utc,
            reviewed_at=None,
        )
        self._local[submission_id] = submission

        saved_remote = False
        if self._db is not None and self._db.is_configured:
            try:
                await self._db.create_product_submission(
                    submission_id=submission_id,
                    barcode=cleaned_barcode,
                    payload_json=normalized_payload.model_dump(),
                    ai_precheck_json=precheck.model_dump(),
                    submitted_at=now_utc,
                )
                saved_remote = True
            except AppError as exc:
                logger.warning(
                    "Supabase product_submissions yazma atlandı (%s); "
                    "gönderim yerel kuyrukta tutuldu.",
                    exc.code,
                )
        return submission, saved_remote

    async def list_submissions(
        self,
        *,
        status: SubmissionStatus | None = "pending",
        limit: int = 50,
    ) -> list[ProductSubmissionOut]:
        by_id: dict[str, ProductSubmissionOut] = {}
        for item in self._local.values():
            if status is None or item.status == status:
                by_id[item.id] = item

        if self._db is not None and self._db.is_configured:
            try:
                remote_rows = await self._db.list_product_submissions(
                    status=status,
                    limit=limit,
                )
                for row in remote_rows:
                    parsed = _row_to_submission(row)
                    if parsed is not None:
                        by_id[parsed.id] = parsed
                        self._local[parsed.id] = parsed
            except AppError as exc:
                logger.warning(
                    "Supabase product_submissions okuma atlandı (%s); yerel kuyruk kullanılıyor.",
                    exc.code,
                )

        items = sorted(by_id.values(), key=lambda s: s.submitted_at, reverse=True)
        return items[: max(1, min(limit, 200))]

    async def get_by_id(self, submission_id: str) -> ProductSubmissionOut | None:
        if self._db is not None and self._db.is_configured:
            try:
                row = await self._db.get_product_submission(submission_id)
                if row is not None:
                    parsed = _row_to_submission(row)
                    if parsed is not None:
                        self._local[parsed.id] = parsed
                        return parsed
            except AppError as exc:
                logger.warning(
                    "Supabase product_submissions tekil okuma atlandı (%s).",
                    exc.code,
                )
        return self._local.get(submission_id)

    async def mark_reviewed(
        self,
        *,
        submission: ProductSubmissionOut,
        new_status: SubmissionStatus,
        reviewer_note: str | None,
    ) -> tuple[ProductSubmissionOut, bool]:
        now_utc = datetime.now(timezone.utc).isoformat().replace("+00:00", "Z")
        cleaned_note = (
            reviewer_note.strip()
            if reviewer_note and reviewer_note.strip()
            else None
        )
        updated = submission.model_copy(
            update={
                "status": new_status,
                "reviewer_note": cleaned_note,
                "reviewed_at": now_utc,
            }
        )
        self._local[updated.id] = updated

        saved_remote = False
        if self._db is not None and self._db.is_configured:
            try:
                row = await self._db.update_product_submission_status(
                    submission_id=updated.id,
                    status=new_status,
                    reviewer_note=cleaned_note,
                    reviewed_at=now_utc,
                )
                saved_remote = row is not None
            except AppError as exc:
                logger.warning(
                    "Supabase product_submissions güncelleme atlandı (%s).",
                    exc.code,
                )
        return updated, saved_remote


@lru_cache(maxsize=1)
def get_submission_store() -> SubmissionStore:
    return SubmissionStore(supabase_db=get_supabase_db())
