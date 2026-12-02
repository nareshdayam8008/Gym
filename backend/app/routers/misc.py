import json
from datetime import timedelta

from fastapi import APIRouter, Depends, Request
from fastapi.responses import Response
from sqlalchemy import case, or_
from sqlalchemy.orm import Session

from ..db import get_db
from ..errors import bad_request, require_valid
from ..models import AuditLog, Member, User
from ..security import current_user, require_admin
from ..services.app_settings import DEFAULTS, get_settings, save_settings
from ..services.audit import audit, diff
from ..services.exporter import to_csv, to_excel, to_pdf
from ..services.membership import latest_memberships
from ..services.reports import expiry_report, membership_report, revenue_report
from ..utils.dates import parse_date, today
from ..utils.validation import normalize_phone, s
from .common import body, page_params

reports_router = APIRouter()
settings_router = APIRouter()
audit_router = APIRouter()
search_router = APIRouter()


@reports_router.get("/{kind}")
def report(kind: str, request: Request, user: User = Depends(require_admin), db: Session = Depends(get_db)):
    q = request.query_params
    to = parse_date(q.get("to")) or today()
    frm = parse_date(q.get("from")) or to - timedelta(days=29)
    if frm > to:
        raise bad_request('"From" date must be before "To" date')
    if kind == "membership":
        r = membership_report(db, frm, to)
    elif kind == "revenue":
        r = revenue_report(db, frm, to)
    elif kind == "expiry":
        has = q.get("from") and q.get("to")
        r = expiry_report(db, frm if has else None, to if has else None)
    else:
        raise bad_request("Unknown report")
    fmt = q.get("format", "json")
    if fmt == "json":
        return r
    name = f"{kind}-report-{frm}-to-{to}"
    audit(db, user=user, action="report.export", entity_type="report", description=f"{user.name} exported {r['title']} ({fmt.upper()})")
    db.commit()
    if fmt == "csv":
        return Response(to_csv(r), media_type="text/csv; charset=utf-8", headers={"Content-Disposition": f'attachment; filename="{name}.csv"'})
    if fmt == "xlsx":
        return Response(to_excel(r), media_type="application/vnd.openxmlformats-officedocument.spreadsheetml.sheet",
                        headers={"Content-Disposition": f'attachment; filename="{name}.xlsx"'})
    if fmt == "pdf":
        return Response(to_pdf(r), media_type="application/pdf", headers={"Content-Disposition": f'attachment; filename="{name}.pdf"'})
    raise bad_request("Unknown export format")


@settings_router.get("")
def read_settings(db: Session = Depends(get_db), _: User = Depends(current_user)):
    return get_settings(db)


@settings_router.put("")
async def write_settings(request: Request, user: User = Depends(require_admin), db: Session = Depends(get_db)):
    b = await body(request)
    old = get_settings(db)
    e, patch = {}, {}
    if "gym_name" in b:
        patch["gym_name"] = s(b["gym_name"])
        if not patch["gym_name"]:
            e["gym_name"] = "Gym name is required"
    if "gym_contact" in b:
        p = normalize_phone(b["gym_contact"])
        if not p:
            e["gym_contact"] = "Enter a valid contact number"
        patch["gym_contact"] = p
    if "gym_address" in b:
        patch["gym_address"] = s(b["gym_address"])
    for k, lo, hi, label in (("expiring_soon_days", 1, 60, "Expiring-soon period"), ("whatsapp_after_expiry_days", 1, 30, "After-expiry delay"),
                             ("whatsapp_due_window_days", 1, 365, "Expired look-back")):
        if k in b:
            try:
                n = int(str(b[k]))
                assert lo <= n <= hi
                patch[k] = n
            except (ValueError, AssertionError):
                e[k] = f"{label} must be between {lo} and {hi}"
    if "expiry_reminders" in b:
        try:
            clean = [{"days": int(str(x["days"])), "enabled": bool(x.get("enabled"))} for x in b["expiry_reminders"] or []]
        except (ValueError, KeyError, TypeError):
            clean = None
        if clean is None or any(not 0 <= x["days"] <= 60 for x in clean):
            e["expiry_reminders"] = "Reminder days must be between 0 and 60"
        elif len({x["days"] for x in clean}) != len(clean):
            e["expiry_reminders"] = "Reminder days must be unique"
        else:
            patch["expiry_reminders"] = sorted(clean, key=lambda x: -x["days"])
    for k in ("expired_notification_enabled", "payment_pending_notifications", "whatsapp_auto_enabled", "whatsapp_require_opt_in"):
        if k in b:
            patch[k] = bool(b[k])
    if "whatsapp_auto_types" in b:
        t = b["whatsapp_auto_types"] or {}
        patch["whatsapp_auto_types"] = {k: bool(t.get(k)) for k in DEFAULTS["whatsapp_auto_types"]}
    if "whatsapp_provider" in b:
        if b["whatsapp_provider"] not in ("", "mock", "meta", "twilio"):
            e["whatsapp_provider"] = "Unknown provider"
        patch["whatsapp_provider"] = b["whatsapp_provider"]
    require_valid(e)
    o, n = diff({k: json.dumps(old[k]) for k in patch}, {k: json.dumps(v) for k, v in patch.items()})
    if n:
        audit(db, user=user, action="settings.update", entity_type="settings", description=f"{user.name} updated settings ({', '.join(n)})", old=o, new=n)
    save_settings(db, patch)
    return get_settings(db)


@audit_router.get("")
def audit_log(request: Request, db: Session = Depends(get_db), _: User = Depends(require_admin)):
    q = request.query_params
    page, size, off = page_params(q, 20)
    query = db.query(AuditLog, Member).outerjoin(Member, Member.id == AuditLog.member_id)
    if q.get("q"):
        like = f"%{q['q']}%"
        query = query.filter(or_(AuditLog.description.ilike(like), AuditLog.user_name.ilike(like)))
    if q.get("entity"):
        query = query.filter(AuditLog.entity_type == q["entity"])
    if q.get("memberId"):
        query = query.filter(AuditLog.member_id == int(q["memberId"]))
    from datetime import datetime
    if parse_date(q.get("from")):
        query = query.filter(AuditLog.created_at >= datetime.combine(parse_date(q["from"]), datetime.min.time()))
    if parse_date(q.get("to")):
        query = query.filter(AuditLog.created_at < datetime.combine(parse_date(q["to"]) + timedelta(days=1), datetime.min.time()))
    total = query.count()
    rows = query.order_by(AuditLog.id.desc()).offset(off).limit(size).all()
    return {"data": [{"id": a.id, "user_id": a.user_id, "user_name": a.user_name, "action": a.action, "entity_type": a.entity_type,
                      "entity_id": a.entity_id, "member_id": a.member_id, "member_name": m.full_name if m else None,
                      "description": a.description, "old_value": a.old_value, "new_value": a.new_value, "created_at": a.created_at}
                     for a, m in rows], "total": total, "page": page, "pageSize": size}


@search_router.get("")
def search(q: str = "", db: Session = Depends(get_db), _: User = Depends(current_user)):
    q = q.strip()
    if len(q) < 2:
        return {"members": []}
    like = f"%{q}%"
    rows = (db.query(Member).filter(or_(Member.full_name.ilike(like), Member.phone.like(like), Member.member_code.ilike(like), Member.email.ilike(like)))
            .order_by(case((Member.member_code == q.upper(), 0), else_=1), Member.full_name).limit(8).all())
    latest = latest_memberships(db, [m.id for m in rows])
    return {"members": [{"id": m.id, "member_code": m.member_code, "full_name": m.full_name, "phone": m.phone, "email": m.email,
                         "status": m.status, "plan_name": latest[m.id].plan_name if m.id in latest else None,
                         "expiry_date": latest[m.id].expiry_date if m.id in latest else None} for m in rows]}
