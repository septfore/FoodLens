"""Uygulama genelinde kullanılan kontrollü hata sınıfı."""


class AppError(Exception):
    """İş kurallarından veya doğrulamalardan dönen kontrollü uygulama hatası."""

    def __init__(
        self,
        *,
        status_code: int,
        code: str,
        message: str,
        suggested_action: str | None = None,
    ) -> None:
        super().__init__(message)
        self.status_code = status_code
        self.code = code
        self.message = message
        self.suggested_action = suggested_action
