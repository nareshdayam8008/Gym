"""Derived status helpers. Nothing computed here is persisted."""
from collections import defaultdict
from datetime import date, timedelta

from sqlalchemy import func
from sqlalchemy.orm import Session

from ..models import Member, Membership, Payment
from ..utils.dates import today
from .app_settings import get_settings


class Ctx:
    def __init__(self, db: Session):
        self.today = today()
        self.soon_days = get_settings(db)["expiring_soon_days"]
        self.soon = self.today + timedelta(days=self.soon_days)


def membership_state(ms: Membership, c: Ctx) -> str:
    if ms.is_cancelled:
        return "cancelled"
    if ms.start_date > c.today:
        return "upcoming"
    if ms.expiry_date < c.today:
        return "expired"
    if ms.expiry_date <= c.soon:
        return "expiring"
    return "active"


def member_state(member: Member, latest: Membership | None, c: Ctx) -> str:
    """Based on the member's latest (furthest-expiring) membership, so an early
    renewal immediately clears "expiring". Admin statuses take precedence."""
    if member.status != "active":
        return member.status
    if latest is None:
        return "no_plan"
    if latest.expiry_date < c.today:
        return "expired"
    if latest.start_date > c.today:
        return "upcoming"
    if latest.expiry_date <= c.soon:
        return "expiring"
    return "active"


def display_status(state: str) -> str:
    return "active" if state in ("expiring", "upcoming") else state


def latest_memberships(db: Session, member_ids=None) -> dict[int, Membership]:
    q = db.query(Membership).filter(Membership.is_cancelled.is_(False))
    if member_ids is not None:
        q = q.filter(Membership.member_id.in_(list(member_ids)))
    out: dict[int, Membership] = {}
    for ms in q.all():
        cur = out.get(ms.member_id)
        if cur is None or (ms.expiry_date, ms.id) > (cur.expiry_date, cur.id):
            out[ms.member_id] = ms
    return out


def latest_membership(db: Session, member_id: int) -> Membership | None:
    return (db.query(Membership).filter(Membership.member_id == member_id, Membership.is_cancelled.is_(False))
            .order_by(Membership.expiry_date.desc(), Membership.id.desc()).first())


def current_membership(db: Session, member_id: int, c: Ctx) -> Membership | None:
    """Only one membership is presented as current: the one in force today
    (latest start if overlapping); else the next upcoming; else the latest."""
    rows = db.query(Membership).filter(Membership.member_id == member_id, Membership.is_cancelled.is_(False)).all()
    in_force = sorted([r for r in rows if r.start_date <= c.today <= r.expiry_date], key=lambda r: (r.start_date, r.id), reverse=True)
    upcoming = sorted([r for r in rows if r.start_date > c.today], key=lambda r: r.start_date)
    latest = sorted(rows, key=lambda r: (r.expiry_date, r.id), reverse=True)
    return (in_force or upcoming or latest or [None])[0]


def paid_by_membership(db: Session, membership_ids=None) -> dict[int, float]:
    q = db.query(Payment.membership_id, func.coalesce(func.sum(Payment.amount_paid), 0)).filter(
        Payment.membership_id.isnot(None), Payment.status.in_(("paid", "partial")))
    if membership_ids is not None:
        q = q.filter(Payment.membership_id.in_(list(membership_ids)))
    return {mid: float(v) for mid, v in q.group_by(Payment.membership_id).all()}


def membership_due(db: Session, ms: Membership) -> float:
    if ms.is_cancelled:
        return 0.0
    paid = paid_by_membership(db, [ms.id]).get(ms.id, 0.0)
    return max(0.0, round(ms.final_amount - paid, 2))


def member_dues(db: Session, member_ids=None) -> dict[int, dict]:
    """{member_id: {"pending": x, "total_paid": y}}"""
    out: dict[int, dict] = defaultdict(lambda: {"pending": 0.0, "total_paid": 0.0})
    mq = db.query(Membership).filter(Membership.is_cancelled.is_(False))
    pq = db.query(Payment)
    if member_ids is not None:
        mq = mq.filter(Membership.member_id.in_(list(member_ids)))
        pq = pq.filter(Payment.member_id.in_(list(member_ids)))
    mss = mq.all()
    paid = paid_by_membership(db, [m.id for m in mss])
    for ms in mss:
        out[ms.member_id]["pending"] += max(0.0, ms.final_amount - paid.get(ms.id, 0.0))
    for p in pq.all():
        if p.status in ("paid", "partial"):
            out[p.member_id]["total_paid"] += p.amount_paid
        if p.membership_id is None and p.status in ("pending", "partial"):
            out[p.member_id]["pending"] += max(0.0, p.final_amount - p.amount_paid)
    for v in out.values():
        v["pending"] = round(v["pending"], 2)
        v["total_paid"] = round(v["total_paid"], 2)
    return out


def ms_dict(ms: Membership, c: Ctx, **extra) -> dict:
    d = {k: getattr(ms, k) for k in ("id", "member_id", "plan_id", "plan_name", "duration_value", "duration_unit",
                                     "start_date", "expiry_date", "expiry_overridden", "price", "discount",
                                     "final_amount", "is_renewal", "is_cancelled", "notes", "created_at")}
    d["state"] = membership_state(ms, c)
    d["days_remaining"] = (ms.expiry_date - c.today).days
    d.update(extra)
    return d


def days_between(a: date, b: date) -> int:
    return (a - b).days
