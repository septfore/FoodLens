"""Yalnızca yöneticinin gördüğü dahili OFF gözlemlenebilirlik ucu (`/v1/admin/off-metrics`).

Kullanıcı arayüzüne hiçbir zaman yansıtılmayan zaman aşımı, boş sonuç,
arka plan ısıtma ve son arama telemetrilerini `X-Admin-Key` korumasıyla sunar.
"""

from __future__ import annotations

from typing import Any

from fastapi import APIRouter, Depends

from app.routers.admin_submissions import require_admin_key
from app.routers.products import get_off_client
from app.services.off_client import OpenFoodFactsClient

router = APIRouter(prefix="/v1/admin", tags=["İzleme (Yönetici)"])


@router.get(
    "/off-metrics",
    dependencies=[Depends(require_admin_key)],
    summary="Open Food Facts canlı arama telemetrisi ve arka plan ısıtma durumu",
)
async def get_off_search_metrics(
    off_client: OpenFoodFactsClient = Depends(get_off_client),
) -> dict[str, Any]:
    return off_client.get_search_metrics()
