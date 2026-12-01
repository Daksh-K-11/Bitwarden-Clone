"""Runtime configuration (environment variables / .env). No secrets in code."""

from functools import lru_cache

from pydantic import Field
from pydantic_settings import BaseSettings, SettingsConfigDict


class Settings(BaseSettings):
    model_config = SettingsConfigDict(env_file=".env", env_file_encoding="utf-8", extra="ignore")

    # Cloudflare R2 (S3-compatible). Credentials live ONLY on this server.
    r2_account_id: str = ""
    r2_access_key_id: str = ""
    r2_secret_access_key: str = ""
    r2_bucket: str = "citadel-vault"

    # Firebase Admin: project id + service account JSON path
    # (GOOGLE_APPLICATION_CREDENTIALS is read by the Admin SDK itself).
    firebase_project_id: str = ""
    # Path to the service-account JSON (relative paths resolve from backend/).
    google_application_credentials: str = ""

    # Reject requests without a valid Firebase App Check token.
    require_app_check: bool = False

    # Require the Firebase account's email to be verified.
    require_email_verified: bool = True

    # Presigned URL lifetime (seconds). Short-lived by design.
    url_ttl_seconds: int = Field(default=300, ge=30, le=3600)

    # Size caps for encrypted objects (bytes).
    max_attachment_bytes: int = 110 * 1024 * 1024
    max_backup_bytes: int = 512 * 1024 * 1024

    # Simple per-user request budget (requests per minute).
    rate_limit_per_minute: int = 120

    # Fail closed: production unless explicitly set to "dev". Dev enables the
    # console mailer fallback (codes printed, never emailed) and an ephemeral
    # OTP pepper.
    env: str = "production"

    # Behind a reverse proxy / load balancer, trust the first X-Forwarded-For
    # hop for per-IP rate limits. Leave False when exposed directly.
    trust_forwarded_for: bool = False

    # Email sign-in codes. Gmail: smtp.gmail.com:465 + a Google App Password.
    smtp_host: str = "smtp.gmail.com"
    smtp_port: int = 465
    smtp_user: str = ""
    smtp_password: str = ""
    smtp_from_name: str = "Citadel"

    # Server-side secret mixed into stored code hashes (HMAC key). Required
    # outside dev; generate with: python -c "import secrets;print(secrets.token_hex(32))"
    otp_pepper: str = ""
    otp_ttl_seconds: int = Field(default=600, ge=60, le=3600)
    otp_resend_cooldown_seconds: int = 60
    otp_max_per_hour: int = 5
    otp_max_attempts: int = 5

    # Account deletion grace period and reminder schedule.
    deletion_grace_days: int = 30
    deletion_reminder_after_days: int = 15
    # Background job loop inside the broker (reminders + permanent purges).
    jobs_enabled: bool = True
    jobs_interval_seconds: int = 3600
    # Sync tombstones (deleted items) are kept this long, then removed. Must
    # stay above the app's full re-sync threshold (150 days).
    tombstone_ttl_days: int = 180
    tombstone_sweep_interval_hours: int = 24

    @property
    def smtp_configured(self) -> bool:
        return bool(self.smtp_user and self.smtp_password)

    @property
    def r2_endpoint(self) -> str:
        return f"https://{self.r2_account_id}.r2.cloudflarestorage.com"

    @property
    def r2_configured(self) -> bool:
        return bool(self.r2_account_id and self.r2_access_key_id and self.r2_secret_access_key)


@lru_cache
def get_settings() -> Settings:
    return Settings()
