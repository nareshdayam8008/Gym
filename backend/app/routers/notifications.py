import asyncio

from fastapi import APIRouter, Depends, Request
from sqlalchemy.orm import Session

from ..db import get_db
from ..models import Member, Notification, User, now
from ..security import current_user, require_admin
from ..services import scheduler
from .common import page_params

router = APIRouter()


def n_dict(n: Notification, m: Member | None):
    return {"id": n.id, "type": n.type, "member_id": n.member_id, "membership_id": n.membership_id, "payment_id": n.payment_id,
            "title": n.title, "message": n.message, "notify_date": n.notify_date, "status": n.status, "is_read": n.is_read,
            "read_at": n.read_at, "created_at": n.created_at, "full_name": m.full_name if m else None,
            "member_code": m.member_code if m else None}


@router.get("")
def list_notifications(request: Request, db: Session = Depends(get_db), _: User = Depends(current_user)):
    q = request.query_params
    page, size, off = page_params(q, 20)
    query = db.query(Notification, Member).outerjoin(Member, Member.id == Notification.member_id)
    if q.get("unread") == "1":
        query = query.filter(Notification.is_read.is_(False))
    t = q.get("type")
    if t == "expiry":
        query = query.filter(Notification.type.like("reminder_%") | Notification.type.in_(("expiry_day", "expired")))
    elif t:
        query = query.filter(Notification.type == t)
    if q.get("memberId"):
        query = query.filter(Notification.member_id == int(q["memberId"]))
    total = query.count()
    rows = query.order_by(Notification.is_read, Notification.id.desc()).offset(off).limit(size).all()
    unread = db.query(Notification).filter(Notification.is_read.is_(False)).count()
    return {"data": [n_dict(n, m) for n, m in rows], "total": total, "page": page, "pageSize": size, "unread": unread}


@router.get("/summary")
def summary(db: Session = Depends(get_db), _: User = Depends(current_user)):
    rows = (db.query(Notification, Member).outerjoin(Member, Member.id == Notification.member_id)
            .filter(Notification.is_read.is_(False)).order_by(Notification.id.desc()).limit(8).all())
    return {"unread": db.query(Notification).filter(Notification.is_read.is_(False)).count(), "latest": [n_dict(n, m) for n, m in rows]}


@router.post("/read-all")
def read_all(db: Session = Depends(get_db), _: User = Depends(current_user)):
    db.query(Notification).filter(Notification.is_read.is_(False)).update({"is_read": True, "read_at": now()})
    db.commit()
    return {"ok": True}


@router.post("/run-checks")
async def run_checks(_: User = Depends(require_admin)):
    return await asyncio.to_thread(scheduler.run_scheduled_jobs)


@router.post("/{nid}/read")
def mark_read(nid: int, db: Session = Depends(get_db), _: User = Depends(current_user)):
    n = db.get(Notification, nid)
    if n:
        n.is_read, n.read_at = True, now()
        db.commit()
    return {"ok": True}


@router.post("/{nid}/unread")
def mark_unread(nid: int, db: Session = Depends(get_db), _: User = Depends(current_user)):
    n = db.get(Notification, nid)
    if n:
        n.is_read, n.read_at = False, None
        db.commit()
    return {"ok": True}
