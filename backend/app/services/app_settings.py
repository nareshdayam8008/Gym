import copy
import json

from sqlalchemy.orm import Session

from ..models import AppSetting

DEFAULTS = {
    "gym_name": "FitZone Gym",
    "gym_contact": "9876543210",
    "gym_address": "",
    "expiring_soon_days": 7,
    # Admin notification reminders (days before expiry; 0 = expiry day)
    "expiry_reminders": [{"days": 7, "enabled": True}, {"days": 3, "enabled": True},
                         {"days": 1, "enabled": True}, {"days": 0, "enabled": True}],
    "expired_notification_enabled": True,
    "payment_pending_notifications": True,
    "whatsapp_provider": "",
    "whatsapp_auto_enabled": False,
    "whatsapp_auto_types": {"before_7": True, "before_3": True, "before_1": True, "expiry_day": True, "after_expiry": True},
    "whatsapp_after_expiry_days": 1,
    "whatsapp_due_window_days": 30,
    "whatsapp_require_opt_in": True,
}


def get_settings(db: Session) -> dict:
    out = copy.deepcopy(DEFAULTS)
    for row in db.query(AppSetting).all():
        if row.key in out:
            try:
                out[row.key] = json.loads(row.value)
            except ValueError:
                pass
    return out


def save_settings(db: Session, patch: dict):
    for k, v in patch.items():
        if k not in DEFAULTS:
            continue
        row = db.get(AppSetting, k)
        if row:
            row.value = json.dumps(v)
        else:
            db.add(AppSetting(key=k, value=json.dumps(v)))
    db.commit()
