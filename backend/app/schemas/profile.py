"""Kullanıcı profili, KVKK açık rıza ve kısıtlama şemaları."""

from typing import Literal
from pydantic import BaseModel, Field, model_validator

RestrictionKind = Literal["allergy", "intolerance", "medical", "preference"]
RestrictionGroupType = Literal["allergen", "substance", "diet"]


class RestrictionCatalogItem(BaseModel):
    code: str
    name_tr: str
    group_type: RestrictionGroupType
    default_kind: RestrictionKind
    is_major_allergen: bool = False


class UserRestrictionInput(BaseModel):
    restriction_code: str | None = None
    custom_term: str | None = None
    kind: RestrictionKind
    warn_traces: bool = False

    @model_validator(mode="after")
    def _validate_code_or_custom(self) -> "UserRestrictionInput":
        code = self.restriction_code.strip() if self.restriction_code else None
        custom = self.custom_term.strip() if self.custom_term else None

        if bool(code) == bool(custom):
            raise ValueError(
                "Ya standart bir restriction_code ya da bir custom_term verilmelidir."
            )
        if custom and len(custom) > 60:
            raise ValueError("Özel kısıtlama terimi en fazla 60 karakter olabilir.")

        self.restriction_code = code
        self.custom_term = custom
        return self


class UserRestrictionItem(BaseModel):
    id: str
    restriction_code: str | None = None
    custom_term: str | None = None
    display_name: str
    kind: RestrictionKind
    warn_traces: bool = False


class ProfileResponse(BaseModel):
    user_id: str
    display_name: str | None = None
    email: str | None = None
    health_consent_at: str | None = None
    has_health_consent: bool
    restrictions: list[UserRestrictionItem] = Field(default_factory=list)


class ConsentUpdateRequest(BaseModel):
    granted: bool


class RestrictionsUpdateRequest(BaseModel):
    restrictions: list[UserRestrictionInput] = Field(
        default_factory=list,
        max_length=50,
    )


class AccountDeleteResponse(BaseModel):
    deleted: bool
    message: str
