"""Faz 4: Abonelik hakları, haftalık kota, hesap silme ve RevenueCat webhook şemaları."""

from __future__ import annotations

from typing import Any, Literal

from pydantic import BaseModel, Field

PlanType = Literal["free", "pro"]
SubscriptionStatusType = Literal[
    "none",
    "active",
    "grace_period",
    "cancelled",
    "expired",
    "billing_issue",
]
SmartFeatureType = Literal["vision_ocr", "compare"]


class WeeklyQuotaOut(BaseModel):
    week_key: str = Field(..., description="ISO UTC hafta anahtarı, ör. 2026-W52")
    enforcement_enabled: bool = True
    is_unlimited: bool = False
    weekly_limit: int = Field(default=3, ge=0)
    used_this_week: int = Field(default=0, ge=0)
    remaining_this_week: int = Field(default=3, ge=0)
    vision_ocr_used: int = Field(default=0, ge=0)
    compare_used: int = Field(default=0, ge=0)
    resets_at_utc: str = Field(..., description="Sonraki Pazartesi 00:00:00Z")


class EntitlementStatusResponse(BaseModel):
    plan: PlanType = "free"
    is_pro: bool = False
    is_authenticated: bool = False
    user_id: str | None = None
    subscription_status: SubscriptionStatusType = "none"
    product_id: str | None = None
    store: str | None = None
    will_renew: bool = False
    expires_at_utc: str | None = None
    quota: WeeklyQuotaOut
    privacy_url: str
    terms_url: str
    privacy_note_tr: str = (
        "Alerjileriniz, hastalıklarınız ve beslenme profiliniz yalnızca cihazınızda "
        "saklanır; sunucuda yalnızca abonelik planı ve haftalık kullanım sayacı tutulur."
    )


class RestorePurchaseResponse(BaseModel):
    restored: bool
    source: Literal["revenuecat_api", "database", "none"]
    message_tr: str
    entitlement: EntitlementStatusResponse


class DeleteAccountResponse(BaseModel):
    deleted: bool
    user_id: str
    auth_user_deleted: bool
    entitlement_data_deleted: bool
    message_tr: str


class RevenueCatWebhookEvent(BaseModel):
    id: str = Field(..., min_length=1, max_length=128)
    type: str = Field(..., min_length=1, max_length=64)
    app_user_id: str | None = None
    original_app_user_id: str | None = None
    aliases: list[str] = Field(default_factory=list)
    entitlement_id: str | None = None
    entitlement_ids: list[str] | None = None
    product_id: str | None = None
    store: str | None = None
    expiration_at_ms: int | None = None
    event_timestamp_ms: int | None = None
    transferred_to: list[str] = Field(default_factory=list)
    transferred_from: list[str] = Field(default_factory=list)
    environment: str | None = None


class RevenueCatWebhookPayload(BaseModel):
    api_version: str | None = None
    event: RevenueCatWebhookEvent


class RevenueCatWebhookResponse(BaseModel):
    ok: bool = True
    event_id: str
    event_type: str
    already_processed: bool = False
    updated_user_ids: list[str] = Field(default_factory=list)
    detail: dict[str, Any] = Field(default_factory=dict)
