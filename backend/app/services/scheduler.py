import asyncio
import logging
from datetime import datetime, timezone

from ..config import settings
from ..db import SessionLocal
from .notifications import generate_expiry_notifications
from .whatsapp.service import whatsapp_service

log = logging.getLogger("scheduler")
last_run: dict | None = None


def run_scheduled_jobs() -> dict | None:
    """Expiry notifications + automatic WhatsApp reminders. Idempotent."""
    global last_run
    db = SessionLocal()
    try:
        n = generate_expiry_notifications(db)
        w = whatsapp_service.run_automatic_reminders(db)
        last_run = {"at": datetime.now(timezone.utc).isoformat(), "notifications": n["created"], "whatsapp": w}
    except Exception:
        log.exception("scheduled jobs failed")
    finally:
        db.close()
    return last_run


async def scheduler_loop():
    await asyncio.sleep(2)
    while True:
        await asyncio.to_thread(run_scheduled_jobs)
        await asyncio.sleep(settings.scheduler_minutes * 60)
