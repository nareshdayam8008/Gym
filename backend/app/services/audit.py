import json
from datetime import date, datetime

from sqlalchemy.orm import Session

from ..models import AuditLog, User


def _default(o):
    if isinstance(o, (date, datetime)):
        return o.isoformat()
    return str(o)


def audit(db: Session, *, user: User | None, action: str, entity_type: str, description: str,
          entity_id: int | None = None, member_id: int | None = None, old=None, new=None):
    """Records an administrative action. Caller commits."""
    db.add(AuditLog(
        user_id=user.id if user else None, user_name=user.name if user else "System", action=action,
        entity_type=entity_type, entity_id=entity_id, member_id=member_id, description=description,
        old_value=json.dumps(old, default=_default) if old is not None else None,
        new_value=json.dumps(new, default=_default) if new is not None else None,
    ))


def diff(old: dict, new: dict):
    o, n = {}, {}
    for k, v in new.items():
        if old.get(k) != v:
            o[k], n[k] = old.get(k), v
    return o, n
