"""Sunucu taraflı haftalık kullanım kotası ve RevenueCat abonelik servisi (Faz 4).

Gizlilik koruyan hibrit model:
- Kişisel sağlık verileri (alerjiler, hastalıklar, profil fotoğrafı) bu serviste
  veya veritabanında ASLA saklanmaz.
- Yalnızca `user_id` (Supabase Auth UUID) veya anonim misafir özeti (`guest:<hash>`),
  `plan` (`free | pro`) ve ISO hafta sayacı (`YYYY-Www`) tutulur.
- Oturum açmış kullanıcılar için kota Supabase `user_id` üzerinden izlendiğinden
  uygulamanın silinip yeniden yüklenmesi haftalık limiti sıfırlayamaz.
"""

from __future__ import annotations

from datetime import datetime, timedelta, timezone
import hashlib
import logging
import re
from typing import Any, Callable

import httpx

from app.config import Settings
from app.errors import AppError
from app.schemas.entitlement import (
    EntitlementStatusResponse,
    RestorePurchaseResponse,
    RevenueCatWebhookPayload,
    RevenueCatWebhookResponse,
    SmartFeatureType,
    SubscriptionStatusType,
    WeeklyQuotaOut,
)
from app.services.auth_verifier import AuthenticatedUser
from app.services.supabase_db import SupabaseDatabaseClient

logger = logging.getLogger(__name__)

_UUID_RE = re.compile(
    r"^[0-9a-fA-F]{8}-[0-9a-fA-F]{4}-[0-9a-fA-F]{4}-[0-9a-fA-F]{4}-[0-9a-fA-F]{12}$"
)
_SAFE_GUEST_ID_RE = re.compile(r"^[A-Za-z0-9_-]{8,80}$")

_GRANT_PRO_EVENTS = frozenset(
    {
        "INITIAL_PURCHASE",
        "RENEWAL",
        "UNCANCELLATION",
        "PRODUCT_CHANGE",
        "NON_RENEWING_PURCHASE",
        "SUBSCRIPTION_EXTENDED",
        "TEMPORARY_ENTITLEMENT_GRANT",
    }
)
_REVOKE_PRO_EVENTS = frozenset(
    {
        "EXPIRATION",
        "SUBSCRIPTION_PAUSED",
    }
)


def current_iso_week_key(now: datetime | None = None) -> str:
    """UTC zamanına göre ISO hafta anahtarı döndürür (ör. `2026-W52`)."""
    dt = (now or datetime.now(timezone.utc)).astimezone(timezone.utc)
    iso_year, iso_week, _ = dt.isocalendar()
    return f"{iso_year}-W{iso_week:02d}"


def next_week_reset_utc(now: datetime | None = None) -> str:
    """Sonraki ISO haftasının başlangıcını (Pazartesi 00:00:00Z) döndürür."""
    dt = (now or datetime.now(timezone.utc)).astimezone(timezone.utc)
    days_until_monday = 7 - dt.weekday()
    monday = (dt + timedelta(days=days_until_monday)).replace(
        hour=0,
        minute=0,
        second=0,
        microsecond=0,
    )
    return monday.isoformat().replace("+00:00", "Z")


def _parse_iso_datetime(raw: str | None) -> datetime | None:
    if not raw:
        return None
    try:
        cleaned = raw.strip()
        if cleaned.endswith("Z"):
            cleaned = cleaned[:-1] + "+00:00"
        dt = datetime.fromisoformat(cleaned)
        if dt.tzinfo is None:
            dt = dt.replace(tzinfo=timezone.utc)
        return dt.astimezone(timezone.utc)
    except ValueError:
        return None


def _ms_to_iso_utc(ms: int | None) -> str | None:
    if ms is None or ms <= 0:
        return None
    dt = datetime.fromtimestamp(ms / 1000.0, tz=timezone.utc)
    return dt.isoformat().replace("+00:00", "Z")


def _hash_token(raw: str) -> str:
    return hashlib.sha256(raw.encode("utf-8")).hexdigest()[:24]


def _normalize_store(raw: str | None) -> str | None:
    if not raw:
        return None
    mapping = {
        "APP_STORE": "app_store",
        "MAC_APP_STORE": "app_store",
        "PLAY_STORE": "play_store",
        "PROMOTIONAL": "promotional",
        "STRIPE": "stripe",
    }
    return mapping.get(raw.strip().upper(), raw.strip().lower()[:32])


def _extract_uuid_candidates(*values: Any) -> list[str]:
    result: list[str] = []
    for val in values:
        if isinstance(val, str):
            cleaned = val.strip().lower()
            if _UUID_RE.fullmatch(cleaned) and cleaned not in result:
                result.append(cleaned)
        elif isinstance(val, list):
            for item in val:
                if isinstance(item, str):
                    cleaned = item.strip().lower()
                    if _UUID_RE.fullmatch(cleaned) and cleaned not in result:
                        result.append(cleaned)
    return result


class QuotaService:
    """Haftalık akıllı kullanım kotası ve abonelik haklarını yönetir."""

    def __init__(
        self,
        settings: Settings,
        *,
        supabase_db: SupabaseDatabaseClient | None = None,
        revenuecat_transport: httpx.AsyncBaseTransport | None = None,
        clock: Callable[[], datetime] | None = None,
    ) -> None:
        self._settings = settings
        self._db = supabase_db if (supabase_db and supabase_db.is_configured) else None
        self._rc_transport = revenuecat_transport
        self._clock = clock or (lambda: datetime.now(timezone.utc))

        # Supabase kapalıysa veya migrasyon 004 henüz uygulanmadıysa bellek içi yedek
        self._entitlements: dict[str, dict[str, Any]] = {}
        self._weekly_usage: dict[tuple[str, str], dict[str, int]] = {}
        self._processed_webhook_ids: set[str] = set()

    def _now(self) -> datetime:
        return self._clock().astimezone(timezone.utc)

    def _resolve_subject_keys(
        self,
        *,
        user: AuthenticatedUser | None,
        guest_id: str | None,
        client_ip: str | None,
    ) -> tuple[str, str | None]:
        """Birincil kota anahtarını (ve misafir için ikincil IP koruma anahtarını) üretir."""
        if user is not None:
            return f"user:{user.user_id}", None

        cleaned_guest = (guest_id or "").strip()
        cleaned_ip = (client_ip or "").strip()
        ip_usable = bool(
            cleaned_ip and cleaned_ip not in ("unknown", "testclient", "127.0.0.1")
        )
        secondary_ip_key = f"guest_ip:{_hash_token(cleaned_ip)}" if ip_usable else None

        if cleaned_guest and _SAFE_GUEST_ID_RE.fullmatch(cleaned_guest):
            return f"guest:{_hash_token(cleaned_guest)}", secondary_ip_key

        fallback_seed = cleaned_ip or "anonymous"
        return f"guest_ip:{_hash_token(fallback_seed)}", None

    async def _load_entitlement_row(self, user_id: str) -> dict[str, Any] | None:
        cleaned = user_id.strip().lower()
        if self._db is not None:
            try:
                remote = await self._db.get_user_entitlement(cleaned)
                if remote is not None:
                    self._entitlements[cleaned] = remote
                    return remote
            except AppError as exc:
                logger.warning(
                    "Supabase user_entitlements okunamadı, yerel önbelleğe düşülüyor (%s): %s",
                    exc.code,
                    exc.message,
                )
        return self._entitlements.get(cleaned)

    async def _save_entitlement_row(self, row: dict[str, Any]) -> dict[str, Any]:
        user_id = str(row["user_id"]).strip().lower()
        row = dict(row)
        row["user_id"] = user_id
        self._entitlements[user_id] = row
        if self._db is not None:
            try:
                saved = await self._db.upsert_user_entitlement(row)
                self._entitlements[user_id] = saved
                return saved
            except AppError as exc:
                logger.warning(
                    "Supabase user_entitlements yazılamadı (%s): %s",
                    exc.code,
                    exc.message,
                )
        return row

    async def _load_usage_counts(
        self,
        *,
        subject_key: str,
        week_key: str,
    ) -> dict[str, int]:
        if self._db is not None:
            try:
                row = await self._db.get_weekly_usage(
                    subject_key=subject_key,
                    week_key=week_key,
                )
                if row is not None:
                    counts = {
                        "vision_ocr_count": int(row.get("vision_ocr_count", 0)),
                        "compare_count": int(row.get("compare_count", 0)),
                        "total_smart_count": int(row.get("total_smart_count", 0)),
                    }
                    self._weekly_usage[(subject_key, week_key)] = counts
                    return counts
            except AppError as exc:
                logger.warning(
                    "Supabase weekly_usage okunamadı (%s): %s",
                    exc.code,
                    exc.message,
                )
        return dict(
            self._weekly_usage.get(
                (subject_key, week_key),
                {
                    "vision_ocr_count": 0,
                    "compare_count": 0,
                    "total_smart_count": 0,
                },
            )
        )

    async def _increment_usage_counts(
        self,
        *,
        subject_key: str,
        week_key: str,
        feature: SmartFeatureType,
    ) -> dict[str, int]:
        if self._db is not None:
            try:
                updated = await self._db.increment_weekly_usage(
                    subject_key=subject_key,
                    week_key=week_key,
                    feature=feature,
                )
                self._weekly_usage[(subject_key, week_key)] = updated
                return updated
            except AppError as exc:
                logger.warning(
                    "Supabase weekly_usage artırılamadı (%s): %s",
                    exc.code,
                    exc.message,
                )

        current = dict(
            self._weekly_usage.get(
                (subject_key, week_key),
                {
                    "vision_ocr_count": 0,
                    "compare_count": 0,
                    "total_smart_count": 0,
                },
            )
        )
        if feature == "vision_ocr":
            current["vision_ocr_count"] += 1
        elif feature == "compare":
            current["compare_count"] += 1
        current["total_smart_count"] += 1
        self._weekly_usage[(subject_key, week_key)] = current
        return current

    def _is_active_pro(
        self,
        row: dict[str, Any] | None,
        *,
        now: datetime,
    ) -> tuple[bool, SubscriptionStatusType, str | None]:
        if not row:
            return False, "none", None
        plan = str(row.get("plan") or "free").lower()
        raw_status = str(row.get("subscription_status") or "none").lower()
        expires_at_raw = row.get("expires_at")
        expires_dt = _parse_iso_datetime(
            str(expires_at_raw) if expires_at_raw is not None else None
        )
        expires_iso = (
            expires_dt.isoformat().replace("+00:00", "Z") if expires_dt else None
        )

        if plan != "pro":
            status: SubscriptionStatusType = (
                raw_status  # type: ignore[assignment]
                if raw_status
                in ("none", "active", "grace_period", "cancelled", "expired", "billing_issue")
                else "none"
            )
            return False, status, expires_iso

        if expires_dt is not None and expires_dt <= now:
            return False, "expired", expires_iso

        if raw_status == "expired":
            return False, "expired", expires_iso

        valid_status: SubscriptionStatusType = (
            raw_status  # type: ignore[assignment]
            if raw_status in ("active", "grace_period", "cancelled", "billing_issue")
            else "active"
        )
        return True, valid_status, expires_iso

    async def get_entitlement_status(
        self,
        *,
        user: AuthenticatedUser | None,
        guest_id: str | None = None,
        client_ip: str | None = None,
    ) -> EntitlementStatusResponse:
        now = self._now()
        week_key = current_iso_week_key(now)
        resets_at = next_week_reset_utc(now)

        entitlement_row = (
            await self._load_entitlement_row(user.user_id)
            if user is not None
            else None
        )
        is_pro, sub_status, expires_iso = self._is_active_pro(
            entitlement_row,
            now=now,
        )

        subject_key, _ = self._resolve_subject_keys(
            user=user,
            guest_id=guest_id,
            client_ip=client_ip,
        )
        counts = await self._load_usage_counts(
            subject_key=subject_key,
            week_key=week_key,
        )
        used = counts["total_smart_count"]
        weekly_limit = (
            self._settings.free_weekly_smart_limit
            if user is not None
            else self._settings.guest_weekly_smart_limit
        )
        is_unlimited = is_pro or not self._settings.quota_enforcement_enabled
        remaining = max(0, weekly_limit - used) if not is_unlimited else weekly_limit

        quota = WeeklyQuotaOut(
            week_key=week_key,
            enforcement_enabled=self._settings.quota_enforcement_enabled,
            is_unlimited=is_unlimited,
            weekly_limit=weekly_limit,
            used_this_week=used,
            remaining_this_week=remaining,
            vision_ocr_used=counts["vision_ocr_count"],
            compare_used=counts["compare_count"],
            resets_at_utc=resets_at,
        )

        return EntitlementStatusResponse(
            plan="pro" if is_pro else "free",
            is_pro=is_pro,
            is_authenticated=user is not None,
            user_id=user.user_id if user is not None else None,
            subscription_status=sub_status,
            product_id=(entitlement_row or {}).get("product_id"),
            store=(entitlement_row or {}).get("store"),
            will_renew=bool((entitlement_row or {}).get("will_renew", False))
            if is_pro
            else False,
            expires_at_utc=expires_iso,
            quota=quota,
            privacy_url=self._settings.legal_privacy_url,
            terms_url=self._settings.legal_terms_url,
        )

    async def ensure_smart_quota_available(
        self,
        *,
        feature: SmartFeatureType,
        user: AuthenticatedUser | None,
        guest_id: str | None = None,
        client_ip: str | None = None,
    ) -> None:
        """Haftalık kota dolduysa 402 `WEEKLY_QUOTA_EXCEEDED` + `OPEN_PAYWALL` fırlatır."""
        if not self._settings.quota_enforcement_enabled:
            return

        now = self._now()
        if user is not None:
            row = await self._load_entitlement_row(user.user_id)
            is_pro, _, _ = self._is_active_pro(row, now=now)
            if is_pro:
                return

        week_key = current_iso_week_key(now)
        subject_key, secondary_ip_key = self._resolve_subject_keys(
            user=user,
            guest_id=guest_id,
            client_ip=client_ip,
        )
        limit = (
            self._settings.free_weekly_smart_limit
            if user is not None
            else self._settings.guest_weekly_smart_limit
        )
        counts = await self._load_usage_counts(
            subject_key=subject_key,
            week_key=week_key,
        )
        exceeded = counts["total_smart_count"] >= limit

        # Misafir kullanıcı uygulamayı silip yeniden yükleyerek yeni guest_id üretse bile
        # aynı IP üzerindeki aşırı misafir denemeleri sunucuda durdurulur.
        if not exceeded and user is None and secondary_ip_key is not None:
            ip_counts = await self._load_usage_counts(
                subject_key=secondary_ip_key,
                week_key=week_key,
            )
            if ip_counts["total_smart_count"] >= max(limit * 3, 9):
                exceeded = True

        if exceeded:
            feature_label = (
                "Akıllı Vision OCR" if feature == "vision_ocr" else "2 Ürün Karşılaştırma"
            )
            if user is None:
                msg = (
                    f"Haftalık ücretsiz {limit} akıllı işlem hakkınız ({feature_label}) doldu. "
                    "Devam etmek için Apple ile Giriş yapıp FoodWise Pro'ya geçebilir "
                    "veya Pazartesi yenilenmesini bekleyebilirsiniz."
                )
            else:
                msg = (
                    f"Bu haftaki {limit} ücretsiz akıllı işlem hakkınız ({feature_label}) doldu. "
                    "Sınırsız Vision OCR ve ürün karşılaştırması için FoodWise Pro'ya "
                    "geçebilirsiniz (kota her Pazartesi 00:00 UTC'de yenilenir)."
                )
            raise AppError(
                status_code=402,
                code="WEEKLY_QUOTA_EXCEEDED",
                message=msg,
                suggested_action="OPEN_PAYWALL",
            )

    async def record_smart_usage(
        self,
        *,
        feature: SmartFeatureType,
        user: AuthenticatedUser | None,
        guest_id: str | None = None,
        client_ip: str | None = None,
    ) -> None:
        """Başarılı akıllı işlem (Vision OCR / A-vs-B kıyaslama) sonrası sayacı artırır."""
        now = self._now()
        week_key = current_iso_week_key(now)
        subject_key, secondary_ip_key = self._resolve_subject_keys(
            user=user,
            guest_id=guest_id,
            client_ip=client_ip,
        )
        await self._increment_usage_counts(
            subject_key=subject_key,
            week_key=week_key,
            feature=feature,
        )
        if user is None and secondary_ip_key is not None:
            await self._increment_usage_counts(
                subject_key=secondary_ip_key,
                week_key=week_key,
                feature=feature,
            )

    async def process_revenuecat_webhook(
        self,
        payload: RevenueCatWebhookPayload,
    ) -> RevenueCatWebhookResponse:
        """RevenueCat abonelik yaşam döngüsü olayını idempotent biçimde işler."""
        event = payload.event
        event_id = event.id.strip()
        event_type = event.type.strip().upper()
        primary_app_user = (
            event.app_user_id or event.original_app_user_id or "unknown"
        ).strip()

        # Idempotency kontrolü
        if event_id in self._processed_webhook_ids:
            return RevenueCatWebhookResponse(
                ok=True,
                event_id=event_id,
                event_type=event_type,
                already_processed=True,
            )

        if self._db is not None:
            try:
                is_new = await self._db.record_revenuecat_webhook_event(
                    event_id=event_id,
                    event_type=event_type,
                    app_user_id=primary_app_user,
                )
                if not is_new:
                    self._processed_webhook_ids.add(event_id)
                    return RevenueCatWebhookResponse(
                        ok=True,
                        event_id=event_id,
                        event_type=event_type,
                        already_processed=True,
                    )
            except AppError as exc:
                logger.warning(
                    "RevenueCat webhook idempotency tablosuna yazılamadı (%s): %s",
                    exc.code,
                    exc.message,
                )

        self._processed_webhook_ids.add(event_id)

        if event_type == "TEST":
            return RevenueCatWebhookResponse(
                ok=True,
                event_id=event_id,
                event_type=event_type,
                detail={"note": "RevenueCat test olayı başarıyla doğrulandı."},
            )

        # TRANSFER olayında kaynak kullanıcıdan alıp hedef kullanıcıya aktar
        if event_type == "TRANSFER":
            updated_ids: list[str] = []
            now_iso = self._now().isoformat().replace("+00:00", "Z")
            for from_uid in _extract_uuid_candidates(event.transferred_from):
                await self._save_entitlement_row(
                    {
                        "user_id": from_uid,
                        "plan": "free",
                        "subscription_status": "expired",
                        "will_renew": False,
                        "expires_at": now_iso,
                        "last_event_at": now_iso,
                    }
                )
                updated_ids.append(from_uid)
            for to_uid in _extract_uuid_candidates(event.transferred_to):
                await self._save_entitlement_row(
                    {
                        "user_id": to_uid,
                        "plan": "pro",
                        "subscription_status": "active",
                        "entitlement_id": self._settings.revenuecat_entitlement_id,
                        "product_id": event.product_id,
                        "store": _normalize_store(event.store),
                        "will_renew": True,
                        "expires_at": _ms_to_iso_utc(event.expiration_at_ms),
                        "revenuecat_app_user_id": to_uid,
                        "last_event_at": now_iso,
                    }
                )
                updated_ids.append(to_uid)
            return RevenueCatWebhookResponse(
                ok=True,
                event_id=event_id,
                event_type=event_type,
                updated_user_ids=updated_ids,
            )

        # Hedef entitlement eşleşmesi kontrolü
        expected_ent = self._settings.revenuecat_entitlement_id.strip().lower()
        event_entitlements = [
            e.strip().lower()
            for e in (event.entitlement_ids or [])
            if isinstance(e, str) and e.strip()
        ]
        if event.entitlement_id and event.entitlement_id.strip():
            event_entitlements.append(event.entitlement_id.strip().lower())
        if event_entitlements and expected_ent not in event_entitlements:
            return RevenueCatWebhookResponse(
                ok=True,
                event_id=event_id,
                event_type=event_type,
                detail={"ignored": "different_entitlement"},
            )

        target_users = _extract_uuid_candidates(
            event.app_user_id,
            event.original_app_user_id,
            event.aliases,
        )
        if not target_users:
            return RevenueCatWebhookResponse(
                ok=True,
                event_id=event_id,
                event_type=event_type,
                detail={"ignored": "non_uuid_app_user_id"},
            )

        expires_iso = _ms_to_iso_utc(event.expiration_at_ms)
        event_iso = (
            _ms_to_iso_utc(event.event_timestamp_ms)
            or self._now().isoformat().replace("+00:00", "Z")
        )
        store = _normalize_store(event.store)

        updated_ids = []
        for uid in target_users:
            if event_type in _GRANT_PRO_EVENTS:
                row = {
                    "user_id": uid,
                    "plan": "pro",
                    "subscription_status": "active",
                    "store": store,
                    "product_id": event.product_id,
                    "entitlement_id": self._settings.revenuecat_entitlement_id,
                    "will_renew": event_type != "NON_RENEWING_PURCHASE",
                    "expires_at": expires_iso,
                    "revenuecat_app_user_id": primary_app_user,
                    "last_event_at": event_iso,
                }
            elif event_type == "CANCELLATION":
                # İptal edilen abonelik dönem sonuna (`expiration_at_ms`) kadar Pro kalır
                expires_dt = _parse_iso_datetime(expires_iso)
                still_valid = expires_dt is None or expires_dt > self._now()
                row = {
                    "user_id": uid,
                    "plan": "pro" if still_valid else "free",
                    "subscription_status": "cancelled" if still_valid else "expired",
                    "store": store,
                    "product_id": event.product_id,
                    "entitlement_id": self._settings.revenuecat_entitlement_id,
                    "will_renew": False,
                    "expires_at": expires_iso,
                    "revenuecat_app_user_id": primary_app_user,
                    "last_event_at": event_iso,
                }
            elif event_type == "BILLING_ISSUE":
                expires_dt = _parse_iso_datetime(expires_iso)
                still_valid = expires_dt is None or expires_dt > self._now()
                row = {
                    "user_id": uid,
                    "plan": "pro" if still_valid else "free",
                    "subscription_status": "billing_issue" if still_valid else "expired",
                    "store": store,
                    "product_id": event.product_id,
                    "entitlement_id": self._settings.revenuecat_entitlement_id,
                    "will_renew": False,
                    "expires_at": expires_iso,
                    "revenuecat_app_user_id": primary_app_user,
                    "last_event_at": event_iso,
                }
            elif event_type in _REVOKE_PRO_EVENTS:
                row = {
                    "user_id": uid,
                    "plan": "free",
                    "subscription_status": "expired",
                    "store": store,
                    "product_id": event.product_id,
                    "entitlement_id": self._settings.revenuecat_entitlement_id,
                    "will_renew": False,
                    "expires_at": expires_iso or event_iso,
                    "revenuecat_app_user_id": primary_app_user,
                    "last_event_at": event_iso,
                }
            else:
                continue

            await self._save_entitlement_row(row)
            updated_ids.append(uid)

        return RevenueCatWebhookResponse(
            ok=True,
            event_id=event_id,
            event_type=event_type,
            updated_user_ids=updated_ids,
        )

    async def sync_entitlement_from_revenuecat(
        self,
        *,
        user: AuthenticatedUser,
        client_ip: str | None = None,
    ) -> RestorePurchaseResponse:
        """Satın Alımları Geri Yükle (Restore Purchases) sunucu eşitlemesi."""
        rc_key = self._settings.revenuecat_secret_api_key.strip()
        if rc_key:
            try:
                async with httpx.AsyncClient(
                    timeout=10.0,
                    transport=self._rc_transport,
                ) as client:
                    resp = await client.get(
                        f"https://api.revenuecat.com/v1/subscribers/{user.user_id}",
                        headers={
                            "Authorization": f"Bearer {rc_key}",
                            "Accept": "application/json",
                        },
                    )
                if resp.status_code == 200:
                    data = resp.json()
                    subscriber = (
                        data.get("subscriber") if isinstance(data, dict) else {}
                    ) or {}
                    entitlements = subscriber.get("entitlements") or {}
                    ent_id = self._settings.revenuecat_entitlement_id
                    ent_obj = entitlements.get(ent_id) if isinstance(entitlements, dict) else None
                    now = self._now()
                    now_iso = now.isoformat().replace("+00:00", "Z")

                    if isinstance(ent_obj, dict):
                        expires_raw = ent_obj.get("expires_date")
                        expires_dt = _parse_iso_datetime(
                            str(expires_raw) if expires_raw else None
                        )
                        is_active = expires_dt is None or expires_dt > now
                        product_id = ent_obj.get("product_identifier")
                        subscriptions = subscriber.get("subscriptions") or {}
                        sub_info = (
                            subscriptions.get(product_id)
                            if isinstance(subscriptions, dict) and product_id
                            else {}
                        ) or {}
                        unsubscribe_detected = bool(
                            sub_info.get("unsubscribe_detected_at")
                        )
                        await self._save_entitlement_row(
                            {
                                "user_id": user.user_id,
                                "plan": "pro" if is_active else "free",
                                "subscription_status": (
                                    ("cancelled" if unsubscribe_detected else "active")
                                    if is_active
                                    else "expired"
                                ),
                                "store": _normalize_store(sub_info.get("store")),
                                "product_id": product_id,
                                "entitlement_id": ent_id,
                                "will_renew": is_active and not unsubscribe_detected,
                                "expires_at": (
                                    expires_dt.isoformat().replace("+00:00", "Z")
                                    if expires_dt
                                    else None
                                ),
                                "revenuecat_app_user_id": user.user_id,
                                "last_event_at": now_iso,
                            }
                        )
                    status = await self.get_entitlement_status(
                        user=user,
                        client_ip=client_ip,
                    )
                    return RestorePurchaseResponse(
                        restored=status.is_pro,
                        source="revenuecat_api",
                        message_tr=(
                            "FoodWise Pro aboneliğiniz başarıyla geri yüklendi."
                            if status.is_pro
                            else "Bu hesap için aktif bir FoodWise Pro aboneliği bulunamadı."
                        ),
                        entitlement=status,
                    )
            except (httpx.HTTPError, ValueError) as exc:
                logger.warning("RevenueCat restore senkronizasyonu başarısız: %s", exc)

        status = await self.get_entitlement_status(
            user=user,
            client_ip=client_ip,
        )
        return RestorePurchaseResponse(
            restored=status.is_pro,
            source="database" if status.is_pro else "none",
            message_tr=(
                "Aktif FoodWise Pro aboneliğiniz doğrulandı."
                if status.is_pro
                else "Bu hesap için aktif abonelik kaydı bulunamadı."
            ),
            entitlement=status,
        )

    async def delete_user_data(self, user_id: str) -> bool:
        """Hesap silme işleminde kullanıcının tüm abonelik ve kota verilerini siler."""
        cleaned = user_id.strip().lower()
        self._entitlements.pop(cleaned, None)
        stale_keys = [
            key
            for key in self._weekly_usage
            if key[0] == f"user:{cleaned}"
        ]
        for key in stale_keys:
            self._weekly_usage.pop(key, None)

        if self._db is not None:
            try:
                return await self._db.delete_user_entitlement_and_usage(cleaned)
            except AppError as exc:
                logger.warning(
                    "Supabase hesap abonelik/kota kayıtları silinemedi (%s): %s",
                    exc.code,
                    exc.message,
                )
                return False
        return True
