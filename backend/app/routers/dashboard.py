from collections import Counter
from datetime import date, datetime

from fastapi import APIRouter, Depends
from sqlalchemy.orm import Session

from ..db import get_db
from ..models import Member, Payment, User, WhatsAppMessage
from ..security import current_user
from ..services.membership import Ctx, latest_memberships, member_dues
from ..services.whatsapp.service import whatsapp_service

router = APIRouter()


@router.get("")
def dashboard(db: Session = Depends(get_db), _: User = Depends(current_user)):
    c = Ctx(db)
    t = c.today
    members = db.query(Member).all()
    latest = latest_memberships(db)
    act = [m for m in members if m.status == "active"]
    in_force = [m for m in act if m.id in latest and latest[m.id].start_date <= t <= latest[m.id].expiry_date]
    expiring = [m for m in in_force if latest[m.id].expiry_date <= c.soon]
    expired = [m for m in act if m.id in latest and latest[m.id].expiry_date < t]
    pays = db.query(Payment).filter(Payment.status.in_(("paid", "partial"))).all()
    dues = member_dues(db)
    months = []
    for i in range(11, -1, -1):
        y, mo = t.year, t.month - i
        while mo <= 0:
            mo += 12
            y -= 1
        months.append(f"{y}-{mo:02d}")
    rev = Counter()
    for p in pays:
        rev[p.payment_date.strftime("%Y-%m")] += p.amount_paid
    joins = Counter(m.joining_date.strftime("%Y-%m") for m in members)
    plan_dist = Counter(latest[m.id].plan_name for m in in_force)
    by_id = {m.id: m for m in members}

    def item(m, extra=None):
        ms = latest[m.id]
        return {"member_id": m.id, "full_name": m.full_name, "phone": m.phone, "plan_name": ms.plan_name,
                "expiry_date": ms.expiry_date, "days_remaining": (ms.expiry_date - t).days, **(extra or {})}

    due = whatsapp_service.due_members(db)
    start = datetime.combine(t, datetime.min.time())
    wa = db.query(WhatsAppMessage).filter(WhatsAppMessage.created_at >= start, WhatsAppMessage.trigger_source != "test").all()
    failed_open = db.query(WhatsAppMessage).filter(WhatsAppMessage.status == "failed").all()
    retried = {w.retry_of for w in db.query(WhatsAppMessage).filter(WhatsAppMessage.retry_of.isnot(None))}
    pending_members = [(mid, d["pending"]) for mid, d in dues.items() if d["pending"] > 0]
    return {
        "today": t,
        "cards": {
            "total_members": len(members), "active_members": len(in_force), "expiring_soon": len(expiring), "expired": len(expired),
            "no_plan": sum(1 for m in act if m.id not in latest), "inactive": len(members) - len(act),
            "total_payments": round(sum(p.amount_paid for p in pays), 2),
            "pending_payments": round(sum(v for _, v in pending_members), 2), "pending_members": len(pending_members),
            "month_revenue": round(sum(p.amount_paid for p in pays if p.payment_date.strftime("%Y-%m") == t.strftime("%Y-%m")), 2),
            "today_revenue": round(sum(p.amount_paid for p in pays if p.payment_date == t), 2), "expiring_soon_days": c.soon_days,
        },
        "charts": {
            "revenue": [{"month": k, "revenue": round(rev[k], 2)} for k in months],
            "new_members": [{"month": k, "members": joins[k]} for k in months],
            "status": [{"name": "Active", "value": len(in_force) - len(expiring)}, {"name": "Expiring Soon", "value": len(expiring)},
                       {"name": "Expired", "value": len(expired)}],
            "plans": [{"name": k, "value": v} for k, v in plan_dist.most_common()],
        },
        "attention": {
            "expiring": [item(m) for m in sorted(expiring, key=lambda m: latest[m.id].expiry_date)[:8]],
            "expired": [item(m) for m in sorted(expired, key=lambda m: latest[m.id].expiry_date, reverse=True)[:8]],
            "dues": [{"member_id": mid, "full_name": by_id[mid].full_name, "phone": by_id[mid].phone, "pending": v}
                     for mid, v in sorted(pending_members, key=lambda x: -x[1])[:8]],
        },
        "whatsapp": {
            "renewal_pending": sum(1 for d in due if d["reminder_status"] in ("pending", "failed")),
            "sent_today": sum(1 for w in wa if w.status != "failed"),
            "delivered_today": sum(1 for w in wa if w.status in ("delivered", "read")),
            "read_today": sum(1 for w in wa if w.status == "read"),
            "failed_today": sum(1 for w in wa if w.status == "failed"),
            "failed_open": sum(1 for w in failed_open if w.id not in retried),
        },
    }
