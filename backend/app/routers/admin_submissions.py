"""Yönetici ürün moderasyon kuyruğu uç noktaları (`/v1/admin/submissions`).

Güvenlik kuralları:
- Tüm uç noktalar `X-Admin-Key` başlığıyla `ADMIN_API_KEY` ortam değişkenini
  sabit zamanlı (`hmac.compare_digest`) doğrular.
- `ADMIN_API_KEY` sunucuda boşsa tüm yönetici uçları güvenli biçimde `503` döner
  (boş anahtarla asla giriş yapılamaz).
- Onay (`approve`) yalnızca `pending` durumundaki bir öneriyi canlı `products`
  kataloğuna `curated` olarak aktarır; red (`reject`) canlı kataloğa hiç dokunmaz.
"""

from __future__ import annotations

import hmac

from fastapi import APIRouter, Depends, Header, Query, Request

from app.config import Settings, get_settings
from app.errors import AppError
from app.schemas.alternative import ProductGroupOut
from app.schemas.submission import (
    ProductSubmissionOut,
    SubmissionListResponse,
    SubmissionReviewRequest,
    SubmissionReviewResponse,
    SubmissionStatus,
)
from app.services.product_store import ProductCatalogStore, get_product_store
from app.services.submission_store import (
    SubmissionStore,
    build_product_from_contribution,
    get_submission_store,
)

router = APIRouter(prefix="/v1/admin/submissions", tags=["Moderasyon (Yönetici)"])


def require_admin_key(
    request: Request,
    x_admin_key: str | None = Header(default=None, alias="X-Admin-Key"),
) -> None:
    """`X-Admin-Key` başlığını sabit zamanlı olarak `ADMIN_API_KEY` ile doğrular."""
    settings: Settings = getattr(request.app.state, "settings", None) or get_settings()
    expected = settings.admin_api_key.strip()
    if not expected:
        raise AppError(
            status_code=503,
            code="ADMIN_NOT_CONFIGURED",
            message=(
                "Yönetici moderasyon anahtarı sunucuda yapılandırılmamış. "
                "`backend/.env` içine `ADMIN_API_KEY` tanımlayın."
            ),
        )
    provided = (x_admin_key or "").strip()
    if not provided or not hmac.compare_digest(
        provided.encode("utf-8"),
        expected.encode("utf-8"),
    ):
        raise AppError(
            status_code=403,
            code="ADMIN_FORBIDDEN",
            message="Geçersiz veya eksik yönetici anahtarı.",
        )


@router.get(
    "",
    response_model=SubmissionListResponse,
    dependencies=[Depends(require_admin_key)],
    summary="Moderasyon kuyruğundaki ürün önerilerini listele",
)
async def list_submissions(
    status: SubmissionStatus | None = Query(default="pending"),
    limit: int = Query(default=50, ge=1, le=200),
    submission_store: SubmissionStore = Depends(get_submission_store),
) -> SubmissionListResponse:
    items = await submission_store.list_submissions(status=status, limit=limit)
    return SubmissionListResponse(submissions=items, total=len(items))


@router.get(
    "/{submission_id}",
    response_model=ProductSubmissionOut,
    dependencies=[Depends(require_admin_key)],
    summary="Tek bir moderasyon gönderimini incele",
)
async def get_submission(
    submission_id: str,
    submission_store: SubmissionStore = Depends(get_submission_store),
) -> ProductSubmissionOut:
    item = await submission_store.get_by_id(submission_id)
    if item is None:
        raise AppError(
            status_code=404,
            code="SUBMISSION_NOT_FOUND",
            message="Moderasyon gönderimi bulunamadı.",
        )
    return item


@router.post(
    "/{submission_id}/approve",
    response_model=SubmissionReviewResponse,
    dependencies=[Depends(require_admin_key)],
    summary="Bekleyen ürün önerisini onayla ve ortak kataloğa (`curated`) aktar",
)
async def approve_submission(
    submission_id: str,
    body: SubmissionReviewRequest | None = None,
    submission_store: SubmissionStore = Depends(get_submission_store),
    product_store: ProductCatalogStore = Depends(get_product_store),
) -> SubmissionReviewResponse:
    submission = await submission_store.get_by_id(submission_id)
    if submission is None:
        raise AppError(
            status_code=404,
            code="SUBMISSION_NOT_FOUND",
            message="Moderasyon gönderimi bulunamadı.",
        )
    if submission.status != "pending":
        raise AppError(
            status_code=409,
            code="SUBMISSION_ALREADY_REVIEWED",
            message=f"Bu gönderim daha önce '{submission.status}' olarak sonuçlandırılmış.",
        )

    payload = submission.payload
    if payload.product_group_key:
        existing_group = await product_store.get_product_group(payload.product_group_key)
        if existing_group is None:
            await product_store.save_product_group(
                ProductGroupOut(
                    key=payload.product_group_key,
                    name_tr=(
                        payload.product_group_name_tr.strip()
                        if payload.product_group_name_tr
                        and payload.product_group_name_tr.strip()
                        else payload.product_group_key.replace("_", " ").title()
                    ),
                    parent_category_tag=payload.category_tag.strip().lower(),
                    expected_unit=payload.quantity_unit,
                    target_pack_value=payload.quantity_value,
                )
            )

    promoted = build_product_from_contribution(
        cleaned_barcode=submission.barcode,
        body=payload,
        approved_curated=True,
    )
    saved_product, saved_product_remote = await product_store.save_product(
        promoted,
        persist_remote=True,
    )
    updated_submission, saved_sub_remote = await submission_store.mark_reviewed(
        submission=submission,
        new_status="approved",
        reviewer_note=body.reviewer_note if body else None,
    )
    return SubmissionReviewResponse(
        submission=updated_submission,
        promoted_product=saved_product.model_dump(),
        saved_to_supabase=saved_product_remote and saved_sub_remote,
        message_tr=(
            f"'{saved_product.name}' onaylandı ve ortak doğrulanmış kataloğa eklendi."
        ),
    )


@router.post(
    "/{submission_id}/reject",
    response_model=SubmissionReviewResponse,
    dependencies=[Depends(require_admin_key)],
    summary="Bekleyen ürün önerisini reddet (canlı kataloğa dokunmaz)",
)
async def reject_submission(
    submission_id: str,
    body: SubmissionReviewRequest | None = None,
    submission_store: SubmissionStore = Depends(get_submission_store),
) -> SubmissionReviewResponse:
    submission = await submission_store.get_by_id(submission_id)
    if submission is None:
        raise AppError(
            status_code=404,
            code="SUBMISSION_NOT_FOUND",
            message="Moderasyon gönderimi bulunamadı.",
        )
    if submission.status != "pending":
        raise AppError(
            status_code=409,
            code="SUBMISSION_ALREADY_REVIEWED",
            message=f"Bu gönderim daha önce '{submission.status}' olarak sonuçlandırılmış.",
        )

    updated_submission, saved_sub_remote = await submission_store.mark_reviewed(
        submission=submission,
        new_status="rejected",
        reviewer_note=body.reviewer_note if body else None,
    )
    return SubmissionReviewResponse(
        submission=updated_submission,
        promoted_product=None,
        saved_to_supabase=saved_sub_remote,
        message_tr="Ürün önerisi reddedildi; canlı katalog etkilenmedi.",
    )
