"""Standart beslenme kısıtlaması kataloğu ve analiz isteği kısıtlama şemaları."""

from typing import Literal
from pydantic import BaseModel, model_validator

RestrictionKind = Literal["allergy", "intolerance", "medical", "preference"]
RestrictionGroupType = Literal["allergen", "substance", "diet"]


class RestrictionCatalogItem(BaseModel):
    code: str
    name_tr: str
    group_type: RestrictionGroupType
    default_kind: RestrictionKind
    is_major_allergen: bool = False


class UserRestrictionInput(BaseModel):
    """Cihazdaki yerel profilden analiz anında gönderilen tek bir kısıtlama.

    Kişisel sağlık verisi sunucuda saklanmaz; yalnızca analiz isteği boyunca
    bellekte değerlendirilir.
    """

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
