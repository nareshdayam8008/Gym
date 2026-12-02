"""All configuration comes from environment variables (or backend/.env).

Secrets — JWT secret and WhatsApp API credentials — exist only here on the
server and are never returned to the app.
"""
import os
from pathlib import Path

BASE_DIR = Path(__file__).resolve().parent.parent
_env = BASE_DIR / ".env"
if _env.exists():
    for line in _env.read_text().splitlines():
        line = line.strip()
        if line and not line.startswith("#") and "=" in line:
            k, v = line.split("=", 1)
            os.environ.setdefault(k.strip(), v.split(" #")[0].strip().strip("'\""))


def env(k: str, d: str = "") -> str:
    return os.environ.get(k, d)


class Settings:
    database_url = env("DATABASE_URL", f"sqlite:///{BASE_DIR / 'data' / 'gym.db'}")
    uploads_dir = Path(env("UPLOADS_DIR", str(BASE_DIR / "data" / "uploads")))
    jwt_secret = env("JWT_SECRET", "dev-only-change-me")
    jwt_hours = int(env("JWT_EXPIRES_HOURS", "12"))
    timezone = env("APP_TIMEZONE", "Asia/Kolkata")
    public_base_url = env("PUBLIC_BASE_URL", "").rstrip("/")
    cors_origins = [o.strip() for o in env("CORS_ORIGINS", "*").split(",") if o.strip()]
    seed_demo = env("SEED_DEMO", "true") == "true"
    admin_email = env("ADMIN_EMAIL", "admin@gym.local")
    admin_password = env("ADMIN_PASSWORD", "Admin@123")
    scheduler_minutes = int(env("SCHEDULER_INTERVAL_MINUTES", "60"))
    production = env("ENVIRONMENT", "development") == "production"
    web_dir = Path(env("WEB_DIR", str(BASE_DIR.parent / "app" / "build" / "web")))

    # WhatsApp: meta | twilio | mock
    wa_provider = env("WHATSAPP_PROVIDER", "mock")
    wa_country_code = env("WHATSAPP_DEFAULT_COUNTRY_CODE", "91")
    meta_token = env("META_WA_ACCESS_TOKEN")
    meta_phone_id = env("META_WA_PHONE_NUMBER_ID")
    meta_api_version = env("META_WA_API_VERSION", "v21.0")
    meta_verify_token = env("META_WA_WEBHOOK_VERIFY_TOKEN")
    meta_app_secret = env("META_WA_APP_SECRET")
    meta_template = env("META_WA_TEMPLATE_NAME")
    meta_template_lang = env("META_WA_TEMPLATE_LANGUAGE", "en")
    twilio_sid = env("TWILIO_ACCOUNT_SID")
    twilio_token = env("TWILIO_AUTH_TOKEN")
    twilio_from = env("TWILIO_WHATSAPP_FROM")


settings = Settings()
if settings.production and settings.jwt_secret == "dev-only-change-me":
    raise RuntimeError("JWT_SECRET must be set in production")
