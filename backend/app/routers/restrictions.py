"""Standart beslenme kısıtlaması kataloğu uç noktası (`GET /v1/restrictions`)."""

from fastapi import APIRouter, Depends

from app.schemas.restriction import RestrictionCatalogItem
from app.services.supabase_db import SupabaseDatabaseClient, get_supabase_db

router = APIRouter(prefix="/v1", tags=["Kısıtlama Kataloğu"])


@router.get(
    "/restrictions",
    response_model=list[RestrictionCatalogItem],
    summary="Standart alerjen ve kısıtlama kataloğunu listele",
)
async def list_restrictions(
    db: SupabaseDatabaseClient = Depends(get_supabase_db),
) -> list[RestrictionCatalogItem]:
    return await db.list_restrictions()
