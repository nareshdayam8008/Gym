from datetime import date, timedelta

from sqlalchemy.exc import IntegrityError
from sqlalchemy.orm import Session

from ..models import Member, Notification
from ..utils.dates import fmt
from ..utils.validation import inr
from .app_settings import get_settings
from .membership import Ctx, latest_memberships

EXPIRED_LOOKBACK_DAYS = 30


def create_notification(db: Session, *, type: str, title: str, message: str, notify_date: date,
                        member_id=None, membership_id=None, payment_id=None) -> bool:
    """Inserts unless a duplicate exists (enforced by unique indexes)."""
    q = db.query(Notification.id).filter(Notification.type == type)
    if membership_id is not None:
        if q.filter(Notification.membership_id == membership_id).first():
            return False
    elif payment_id is not None:
        if q.filter(Notification.payment_id == payment_id, Notification.membership_id.is_(None)).first():
            return False
    try:
        with db.begin_nested():
            db.add(Notification(type=type, title=title, message=message, notify_date=notify_date,
                                member_id=member_id, membership_id=membership_id, payment_id=payment_id))
        return True
    except IntegrityError:
        return False


def generate_expiry_notifications(db: Session) -> dict:
    """Idempotent: each (membership, type) is created once. If the server was
    down on the exact reminder day, the tightest window that still applies is
    generated instead (never older, less relevant ones)."""
    s = get_settings(db)
    c = Ctx(db)
    enabled = sorted(int(r["days"]) for r in s["expiry_reminders"] if r["enabled"])
    members = {m.id: m for m in db.query(Member).filter(Member.status == "active").all()}
    created = 0
    for mid, ms in latest_memberships(db, members.keys()).items():
        if ms.start_date > c.today:
            continue
        remaining = (ms.expiry_date - c.today).days
        if remaining < -EXPIRED_LOOKBACK_DAYS:
            continue
        name, exp = members[mid].full_name, fmt(ms.expiry_date)
        if remaining < 0:
            if s["expired_notification_enabled"] and create_notification(
                    db, type="expired", member_id=mid, membership_id=ms.id, notify_date=c.today,
                    title="🔔 Membership Expired", message=f"Member: {name}\nPlan: {ms.plan_name}\nExpired On: {exp}"):
                created += 1
            continue
        if remaining == 0:
            if 0 in enabled and create_notification(
                    db, type="expiry_day", member_id=mid, membership_id=ms.id, notify_date=c.today,
                    title="Membership expires today",
                    message=f"{name}'s plan ({ms.plan_name}) expires today.\nExpiry Date: {exp}"):
                created += 1
            continue
        window = next((d for d in enabled if d > 0 and remaining <= d), None)
        if window is None:
            continue
        if create_notification(db, type=f"reminder_{window}", member_id=mid, membership_id=ms.id, notify_date=c.today,
                               title="Plan expiring soon",
                               message=f"{name} – Plan expires in {remaining} day{'' if remaining == 1 else 's'}\nPlan: {ms.plan_name}\nExpiry Date: {exp}"):
            created += 1
    db.commit()
    return {"created": created}


def payment_notifications(db: Session, payment, member, status: str, due: float, paid: float, when: date):
    from ..utils.dates import today
    if status in ("paid", "partial") and paid > 0:
        create_notification(db, type="payment_received", member_id=member.id, payment_id=payment.id, notify_date=when,
                            title="Payment received", message=f"{inr(paid)} received from {member.full_name}.")
    if status in ("pending", "partial") and due > 0 and get_settings(db)["payment_pending_notifications"]:
        create_notification(db, type="payment_pending", member_id=member.id, payment_id=payment.id, notify_date=today(),
                            title="Payment pending", message=f"{inr(due)} payment is pending from {member.full_name}.")
