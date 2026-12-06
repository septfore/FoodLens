"""Kullanıcı profili, kısıtlama kataloğu ve KVKK uç noktaları.

Tüm uç noktalar geçerli Supabase JWT gerektirir ve kullanıcı kimliğini
yalnızca doğrulanmış belirteçten (`current_user.user_id`) alır.
"""

from fastapi import APIRouter, Depends

from app.auth import AuthenticatedUser, get_current_user
from app.schemas.profile import (
    AccountDeleteResponse,
    ConsentUpdateRequest,
    ProfileResponse,
    RestrictionCatalogItem,
    RestrictionsUpdateRequest,
)
from app.services.supabase_db import SupabaseDatabaseClient, get_supabase_db

router = APIRouter(prefix="/v1", tags=["Profil ve KVKK"])


@router.get(
    "/restrictions",
    response_model=list[RestrictionCatalogItem],
    summary="Standart beslenme kısıtlaması kataloğunu listele",
)
async def list_restrictions(
    _current_user: AuthenticatedUser = Depends(get_current_user),
    db: SupabaseDatabaseClient = Depends(get_supabase_db),
) -> list[RestrictionCatalogItem]:
    return await db.list_restrictions()


@router.get(
    "/me/profile",
    response_model=ProfileResponse,
    summary="Giriş yapmış kullanıcının profilini ve kısıtlamalarını getir",
)
async def get_my_profile(
    current_user: AuthenticatedUser = Depends(get_current_user),
    db: SupabaseDatabaseClient = Depends(get_supabase_db),
) -> ProfileResponse:
    return await db.get_or_create_profile(
        user_id=current_user.user_id,
        email=current_user.email,
    )


@router.post(
    "/me/consent",
    response_model=ProfileResponse,
    summary="KVKK sağlık verisi açık rızasını ver veya geri çek",
)
async def update_my_consent(
    body: ConsentUpdateRequest,
    current_user: AuthenticatedUser = Depends(get_current_user),
    db: SupabaseDatabaseClient = Depends(get_supabase_db),
) -> ProfileResponse:
    return await db.set_health_consent(
        user_id=current_user.user_id,
        email=current_user.email,
        granted=body.granted,
    )


@router.put(
    "/me/restrictions",
    response_model=ProfileResponse,
    summary="Kullanıcının beslenme kısıtlamalarını güncelle",
)
async def replace_my_restrictions(
    body: RestrictionsUpdateRequest,
    current_user: AuthenticatedUser = Depends(get_current_user),
    db: SupabaseDatabaseClient = Depends(get_supabase_db),
) -> ProfileResponse:
    return await db.replace_user_restrictions(
        user_id=current_user.user_id,
        email=current_user.email,
        items=body.restrictions,
    )


@router.delete(
    "/me",
    response_model=AccountDeleteResponse,
    summary="Kullanıcı hesabını ve tüm verilerini kalıcı olarak sil (KVKK)",
)
async def delete_my_account(
    current_user: AuthenticatedUser = Depends(get_current_user),
    db: SupabaseDatabaseClient = Depends(get_supabase_db),
) -> AccountDeleteResponse:
    await db.delete_account(user_id=current_user.user_id)
    return AccountDeleteResponse(
        deleted=True,
        message="Hesabınız ve ilişkili tüm verileriniz kalıcı olarak silindi.",
    )
