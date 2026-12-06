"""Ürün sorgulama uç noktası (`GET /v1/products/{barcode}`)."""

from functools import lru_cache
from fastapi import APIRouter, Depends

from app.config import get_settings
from app.schemas.product import ProductResponse
from app.services.off_client import OpenFoodFactsClient

router = APIRouter(prefix="/v1/products", tags=["Ürünler"])


@lru_cache
def get_off_client() -> OpenFoodFactsClient:
    """Paylaşılan (önbellekli) OpenFoodFactsClient örneğini döner."""
    return OpenFoodFactsClient(get_settings())


@router.get(
    "/{barcode}",
    response_model=ProductResponse,
    summary="Barkod ile ürün bilgisi getir",
)
async def get_product_by_barcode(
    barcode: str,
    off_client: OpenFoodFactsClient = Depends(get_off_client),
) -> ProductResponse:
    return await off_client.fetch_product(barcode)
