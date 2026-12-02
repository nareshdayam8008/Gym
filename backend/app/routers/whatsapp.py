from datetime import datetime

from fastapi import APIRouter, Depends, Request
from sqlalchemy import or_
from sqlalchemy.orm import Session

from ..db import get_db
from ..errors import ApiError, bad_request, not_found
from ..models import Member, Membership, User, WhatsAppMessage, WhatsAppTemplate, now
from ..security import current_user, require_admin
from ..services.audit import audit
from ..services.whatsapp.interface import MESSAGE_TYPES
from ..services.whatsapp.service import whatsapp_service as svc
from ..services.whatsapp.templates import DEFAULT_TEMPLATES, PLACEHOLDERS, unknown_placeholders
from ..utils.dates import parse_date, today
from ..utils.validation import s
from .common import body, page_params
from .members import wa_dict

router = APIRouter()


def as_type(v):
    return v if v in MESSAGE_TYPES else None


@router.get("/due")
def due(db: Session = Depends(get_db), _: User = Depends(current_user)):
    return svc.due_members(db)


@router.get("/preview/{mid}")
def preview(mid: int, type: str | None = None, db: Session = Depends(get_db), _: User = Depends(current_user)):
    return svc.preview(db, mid, as_type(type))


@router.post("/send")
async def send(request: Request, user: User = Depends(current_user), db: Session = Depends(get_db)):
    b = await body(request)
    mid = int(b.get("memberId") or 0)
    r = svc.send_to_member(db, mid, as_type(b.get("type")), b.get("body"), user, bool(b.get("force")), "manual")
    m = db.get(Member, mid)
    audit(db, user=user, action="whatsapp.send", entity_type="whatsapp_message", entity_id=r["id"], member_id=mid,
          description=f"{user.name} sent WhatsApp {b.get('type') or 'renewal'} message to {m.full_name if m else mid} ({r['status']})")
    db.commit()
    return r


@router.post("/send-bulk")
async def send_bulk(request: Request, user: User = Depends(current_user), db: Session = Depends(get_db)):
    """Each member gets the reminder type matching their days remaining."""
    b = await body(request)
    ids = [d["member_id"] for d in svc.due_members(db)] if b.get("all") else [int(x) for x in b.get("memberIds") or []]
    if not ids:
        raise bad_request("Select at least one member")
    if len(ids) > 500:
        raise bad_request("Too many members in one batch (max 500)")
    out = {"sent": 0, "failed": 0, "skipped": []}
    for mid in ids:
        p = svc.preview(db, mid)
        if not p["eligible"]:
            out["skipped"].append({"memberId": mid, "name": p["memberName"], "reason": p["ineligibleReason"]})
            continue
        if p["alreadySent"] and not b.get("force"):
            out["skipped"].append({"memberId": mid, "name": p["memberName"], "reason": "Already sent for this reminder period"})
            continue
        try:
            r = svc.send_to_member(db, mid, user=user, force=True)
            out["failed" if r["status"] == "failed" else "sent"] += 1
        except ApiError as e:
            out["skipped"].append({"memberId": mid, "name": p["memberName"], "reason": e.message})
    audit(db, user=user, action="whatsapp.bulk_send", entity_type="whatsapp_message",
          description=f"{user.name} sent bulk WhatsApp renewal reminders: {out['sent']} sent, {out['failed']} failed, {len(out['skipped'])} skipped")
    db.commit()
    return out


@router.get("/messages")
def messages(request: Request, db: Session = Depends(get_db), _: User = Depends(current_user)):
    q = request.query_params
    page, size, off = page_params(q, 15)
    query = (db.query(WhatsAppMessage, Member, Membership).outerjoin(Member, Member.id == WhatsAppMessage.member_id)
             .outerjoin(Membership, Membership.id == WhatsAppMessage.membership_id))
    if q.get("status"):
        query = query.filter(WhatsAppMessage.status == q["status"])
    if q.get("type"):
        query = query.filter(WhatsAppMessage.message_type == q["type"])
    if q.get("memberId"):
        query = query.filter(WhatsAppMessage.member_id == int(q["memberId"]))
    if parse_date(q.get("from")):
        query = query.filter(WhatsAppMessage.created_at >= datetime.combine(parse_date(q["from"]), datetime.min.time()))
    if q.get("q"):
        like = f"%{q['q']}%"
        query = query.filter(or_(Member.full_name.ilike(like), WhatsAppMessage.to_number.like(like)))
    total = query.count()
    rows = query.order_by(WhatsAppMessage.id.desc()).offset(off).limit(size).all()
    users = {u.id: u.name for u in db.query(User).all()}
    retried = {r for (r,) in db.query(WhatsAppMessage.retry_of).filter(WhatsAppMessage.retry_of.isnot(None))}
    return {"data": [wa_dict(w, full_name=m.full_name if m else None, member_code=m.member_code if m else None,
                             plan_name=ms.plan_name if ms else None, expiry_date=ms.expiry_date if ms else None,
                             sent_by_name=users.get(w.sent_by), retried=w.id in retried) for w, m, ms in rows],
            "total": total, "page": page, "pageSize": size}


@router.post("/messages/{wid}/retry")
def retry(wid: int, user: User = Depends(current_user), db: Session = Depends(get_db)):
    r = svc.retry(db, wid, user)
    audit(db, user=user, action="whatsapp.retry", entity_type="whatsapp_message", entity_id=r["id"],
          description=f"{user.name} retried failed WhatsApp message #{wid} ({r['status']})")
    db.commit()
    return r


@router.get("/stats")
def stats(db: Session = Depends(get_db), _: User = Depends(current_user)):
    rows = db.query(WhatsAppMessage).filter(WhatsAppMessage.trigger_source != "test").all()
    t = today()
    out = {k: sum(1 for w in rows if w.status == k) for k in ("pending", "sent", "delivered", "read", "failed")}
    out["total"] = len(rows)
    out["sent_today"] = sum(1 for w in rows if w.created_at.date() == t and w.status != "failed")
    return out


@router.get("/templates")
def templates(db: Session = Depends(get_db), _: User = Depends(current_user)):
    return {"templates": svc.templates(db), "placeholders": PLACEHOLDERS}


@router.put("/templates/{type}")
async def save_template(type: str, request: Request, user: User = Depends(require_admin), db: Session = Depends(get_db)):
    if not as_type(type):
        raise not_found("Template")
    text = s((await body(request)).get("body"))
    if not text:
        raise bad_request("Message cannot be empty", {"body": "Required"})
    if len(text) > 1024:
        raise bad_request("Message must be 1024 characters or fewer", {"body": "Too long"})
    unknown = unknown_placeholders(text)
    if unknown:
        raise bad_request("Unknown placeholder(s): " + ", ".join("{{" + u + "}}" for u in unknown), {"body": "Unknown placeholder"})
    name = next(d["name"] for d in DEFAULT_TEMPLATES if d["type"] == type)
    row = db.get(WhatsAppTemplate, type)
    old = row.body if row else next(d["body"] for d in DEFAULT_TEMPLATES if d["type"] == type)
    if row:
        row.body, row.updated_at = text, now()
    else:
        db.add(WhatsAppTemplate(type=type, name=name, body=text))
    audit(db, user=user, action="whatsapp.template_update", entity_type="whatsapp_template",
          description=f'{user.name} updated WhatsApp template "{name}"', old={"body": old}, new={"body": text})
    db.commit()
    return {"ok": True}


@router.post("/templates/{type}/reset")
def reset_template(type: str, user: User = Depends(require_admin), db: Session = Depends(get_db)):
    row = db.get(WhatsAppTemplate, type)
    if row:
        db.delete(row)
    audit(db, user=user, action="whatsapp.template_reset", entity_type="whatsapp_template", description=f"{user.name} reset WhatsApp template {type} to default")
    db.commit()
    return {"ok": True}


@router.get("/provider")
def provider(db: Session = Depends(get_db), _: User = Depends(require_admin)):
    return svc.provider_info(db)


@router.post("/test")
async def test(request: Request, user: User = Depends(require_admin), db: Session = Depends(get_db)):
    b = await body(request)
    r = svc.send_test(db, s(b.get("to")), s(b.get("body")), user)
    audit(db, user=user, action="whatsapp.test", entity_type="whatsapp_message", entity_id=r["id"],
          description=f"{user.name} sent a WhatsApp test message ({r['status']})")
    db.commit()
    return r
