import base64
import re
import time
from pathlib import Path

from fastapi import APIRouter, Depends, Request
from fastapi.responses import FileResponse
from sqlalchemy import func, or_
from sqlalchemy.orm import Session

from ..config import settings
from ..db import get_db
from ..errors import bad_request, conflict, not_found, require_valid
from ..models import Member, Membership, Payment, User, WhatsAppMessage, now
from ..security import ADMINS, current_user
from ..services.audit import audit, diff
from ..services.membership import (Ctx, current_membership, display_status, latest_memberships, member_dues, member_state,
                                   ms_dict, paid_by_membership)
from ..services.notifications import create_notification
from ..utils.dates import parse_date, today
from ..utils.validation import check_date, is_email, normalize_phone, one_of, opt, s
from .common import body, page_params

router = APIRouter()
GENDERS = ("male", "female", "other")
STATUSES = ("active", "inactive", "suspended")
FIELDS = ("full_name", "gender", "date_of_birth", "phone", "whatsapp_number", "whatsapp_opt_in", "email", "address",
          "emergency_contact_name", "emergency_contact_phone", "joining_date", "status", "notes", "photo_path")


def member_dict(m: Member, **extra):
    d = {k: getattr(m, k) for k in ("id", "member_code", "created_at", "updated_at", *FIELDS)}
    d.update(extra)
    return d


def validate(db: Session, b: dict, existing: Member | None = None):
    e = {}
    name = s(b.get("full_name"))
    if not name:
        e["full_name"] = "Full name is required"
    elif not 2 <= len(name) <= 100:
        e["full_name"] = "Name must be 2–100 characters"
    elif not re.fullmatch(r"[^\W\d_][\w .'\-]*", name) or re.search(r"\d", name):
        e["full_name"] = "Name can contain only letters, spaces, dots and hyphens"
    phone = normalize_phone(b.get("phone"))
    if not s(b.get("phone")):
        e["phone"] = "Phone number is required"
    elif not phone:
        e["phone"] = "Enter a valid 10-digit mobile number (or +countrycode number)"
    wa = normalize_phone(b.get("whatsapp_number")) if s(b.get("whatsapp_number")) else None
    if s(b.get("whatsapp_number")) and not wa:
        e["whatsapp_number"] = "Enter a valid WhatsApp number"
    email = (opt(b.get("email")) or "").lower() or None
    if email and not is_email(email):
        e["email"] = "Enter a valid email address"
    gender = one_of(e, "gender", b.get("gender"), GENDERS, "Gender", required=False)
    dob = check_date(e, "date_of_birth", b.get("date_of_birth"), "Date of birth", required=False)
    if dob and "date_of_birth" not in e:
        if dob >= today():
            e["date_of_birth"] = "Date of birth must be in the past"
        elif dob.year < 1900:
            e["date_of_birth"] = "Enter a realistic date of birth"
    joined = check_date(e, "joining_date", b.get("joining_date"), "Joining date")
    ec = normalize_phone(b.get("emergency_contact_phone")) if s(b.get("emergency_contact_phone")) else None
    if s(b.get("emergency_contact_phone")) and not ec:
        e["emergency_contact_phone"] = "Enter a valid emergency contact number"
    elif ec and ec == phone:
        e["emergency_contact_phone"] = "Emergency contact should differ from member phone"
    status = one_of(e, "status", b.get("status") or "active", STATUSES, "Status") if existing else "active"
    if len(s(b.get("notes"))) > 2000:
        e["notes"] = "Notes are too long"
    require_valid(e)

    ex_id = existing.id if existing else -1
    dup = db.query(Member).filter(Member.phone == phone, Member.id != ex_id).first()
    if dup:
        raise conflict(f"Phone number already registered to {dup.full_name} ({dup.member_code})", {"phone": "Duplicate phone number"})
    if email:
        dup = db.query(Member).filter(func.lower(Member.email) == email, Member.id != ex_id).first()
        if dup:
            raise conflict(f"Email already registered to {dup.full_name} ({dup.member_code})", {"email": "Duplicate email"})
    if dob and not b.get("confirmDuplicate"):
        dup = db.query(Member).filter(func.lower(Member.full_name) == name.lower(), Member.date_of_birth == dob, Member.id != ex_id).first()
        if dup:
            raise conflict(f"A member with the same name and date of birth exists ({dup.member_code}). Save anyway?", code="POSSIBLE_DUPLICATE")
    return {"full_name": name, "phone": phone, "whatsapp_number": wa, "whatsapp_opt_in": bool(b.get("whatsapp_opt_in")),
            "email": email, "gender": gender, "date_of_birth": dob, "address": opt(b.get("address")),
            "emergency_contact_name": opt(b.get("emergency_contact_name")), "emergency_contact_phone": ec,
            "joining_date": joined, "status": status, "notes": opt(b.get("notes"))}


def save_photo(data_url, code: str) -> str | None:
    """Accepts a data: URL (or raw base64 JPEG) from the app and stores it on disk."""
    if not isinstance(data_url, str) or not data_url:
        return None
    m = re.fullmatch(r"data:image/(png|jpe?g|webp);base64,([A-Za-z0-9+/=]+)", data_url)
    if not m:
        raise bad_request("Photo must be a PNG, JPG or WEBP image", {"photo": "Invalid image"})
    raw = base64.b64decode(m.group(2))
    if len(raw) > 2 * 1024 * 1024:
        raise bad_request("Photo must be smaller than 2 MB", {"photo": "Image too large"})
    d = settings.uploads_dir / "members"
    d.mkdir(parents=True, exist_ok=True)
    ext = "jpg" if m.group(1).startswith("jp") else m.group(1)
    name = f"{code}-{int(time.time() * 1000)}.{ext}"
    (d / name).write_bytes(raw)
    return f"members/{name}"


@router.get("")
def list_members(request: Request, db: Session = Depends(get_db), _: User = Depends(current_user)):
    q = request.query_params
    c = Ctx(db)
    page, size, off = page_params(q, 10)
    query = db.query(Member)
    if q.get("q"):
        like = f"%{q['q'].strip()}%"
        query = query.filter(or_(Member.full_name.ilike(like), Member.phone.like(like), Member.member_code.ilike(like),
                                 Member.email.ilike(like), Member.whatsapp_number.like(like)))
    members = query.all()
    latest = latest_memberships(db, [m.id for m in members])
    dues = member_dues(db, [m.id for m in members])
    rows = []
    for m in members:
        lm = latest.get(m.id)
        st = member_state(m, lm, c)
        rows.append((m, lm, st, dues[m.id]))
    status = q.get("status")
    if status:
        keep = {"active": ("active", "expiring", "upcoming"), "expiring": ("expiring",), "expired": ("expired",),
                "inactive": ("inactive",), "suspended": ("suspended",), "no_plan": ("no_plan",)}.get(status)
        if keep:
            rows = [r for r in rows if r[2] in keep]
    if q.get("planId"):
        rows = [r for r in rows if r[1] and str(r[1].plan_id) == q["planId"]]
    ef, et = parse_date(q.get("expiryFrom")), parse_date(q.get("expiryTo"))
    if ef:
        rows = [r for r in rows if r[1] and r[1].expiry_date >= ef]
    if et:
        rows = [r for r in rows if r[1] and r[1].expiry_date <= et]
    if q.get("pendingPayment") == "1":
        rows = [r for r in rows if r[3]["pending"] > 0]
    sort = q.get("sort")
    key = {"name": lambda r: r[0].full_name.lower(), "code": lambda r: r[0].member_code,
           "expiry": lambda r: (r[1] is None, r[1].expiry_date if r[1] else None)}.get(sort)
    rows.sort(key=key) if key else rows.sort(key=lambda r: -r[0].id)
    data = [{
        "id": m.id, "member_code": m.member_code, "full_name": m.full_name, "phone": m.phone, "email": m.email,
        "gender": m.gender, "photo_path": m.photo_path, "joining_date": m.joining_date, "admin_status": m.status,
        "whatsapp_opt_in": m.whatsapp_opt_in, "membership_id": lm.id if lm else None, "plan_name": lm.plan_name if lm else None,
        "start_date": lm.start_date if lm else None, "expiry_date": lm.expiry_date if lm else None, "state": st,
        "display_status": display_status(st), "pending": d["pending"], "total_paid": d["total_paid"],
        "days_remaining": (lm.expiry_date - c.today).days if lm else None,
    } for m, lm, st, d in rows[off:off + size]]
    return {"data": data, "total": len(rows), "page": page, "pageSize": size}


@router.get("/{mid}")
def get_member(mid: int, db: Session = Depends(get_db), _: User = Depends(current_user)):
    m = db.get(Member, mid)
    if not m:
        raise not_found("Member")
    c = Ctx(db)
    users = {u.id: u.name for u in db.query(User).all()}
    mss = db.query(Membership).filter(Membership.member_id == mid).order_by(Membership.start_date.desc(), Membership.id.desc()).all()
    paid = paid_by_membership(db, [x.id for x in mss])
    memberships = [ms_dict(x, c, paid=paid.get(x.id, 0.0), created_by_name=users.get(x.created_by),
                           due=0.0 if x.is_cancelled else max(0.0, round(x.final_amount - paid.get(x.id, 0.0), 2))) for x in mss]
    pays = db.query(Payment).filter(Payment.member_id == mid).order_by(Payment.payment_date.desc(), Payment.id.desc()).all()
    payments = [payment_dict(p, created_by_name=users.get(p.created_by)) for p in pays]
    dues = member_dues(db, [mid])[mid]
    latest = latest_memberships(db, [mid]).get(mid)
    st = member_state(m, latest, c)
    cur = current_membership(db, mid, c)
    last_pay = next((p for p in payments if p["status"] in ("paid", "partial")), None)
    wa = db.query(WhatsAppMessage).filter(WhatsAppMessage.member_id == mid).order_by(WhatsAppMessage.id.desc()).limit(50).all()
    return {
        "member": member_dict(m, state=st, display_status=display_status(st)),
        "current": next((x for x in memberships if x["id"] == cur.id), None) if cur else None,
        "memberships": memberships, "payments": payments,
        "whatsapp": [wa_dict(w, sent_by_name=users.get(w.sent_by)) for w in wa],
        "summary": {"total_paid": dues["total_paid"], "pending": dues["pending"], "last_payment": last_pay},
    }


def payment_dict(p: Payment, **extra):
    d = {k: getattr(p, k) for k in ("id", "payment_code", "member_id", "membership_id", "plan_name", "amount", "discount",
                                    "final_amount", "amount_paid", "payment_method", "payment_date", "transaction_ref",
                                    "status", "notes", "created_at")}
    d.update(extra)
    return d


def wa_dict(w: WhatsAppMessage, **extra):
    d = {k: getattr(w, k) for k in ("id", "member_id", "membership_id", "message_type", "content", "to_number", "provider",
                                    "provider_message_id", "status", "failure_reason", "trigger_source", "retry_of",
                                    "created_at", "sent_at", "delivered_at", "read_at")}
    d.update(extra)
    return d


@router.get("/{mid}/photo")
def photo(mid: int, db: Session = Depends(get_db), _: User = Depends(current_user)):
    m = db.get(Member, mid)
    if not m or not m.photo_path:
        raise not_found("Photo")
    root = settings.uploads_dir.resolve()
    f = (root / m.photo_path).resolve()
    if root not in f.parents or not f.exists():
        raise not_found("Photo")
    return FileResponse(f, headers={"Cache-Control": "private, max-age=86400"})


@router.post("", status_code=201)
async def create_member(request: Request, user: User = Depends(current_user), db: Session = Depends(get_db)):
    b = await body(request)
    v = validate(db, b)
    m = Member(member_code=f"TMP-{time.time()}", created_by=user.id, whatsapp_opt_in_at=now() if v["whatsapp_opt_in"] else None, **v)
    db.add(m)
    db.flush()
    m.member_code = f"GYM{m.id:04d}"
    m.photo_path = save_photo(b.get("photo"), m.member_code)
    audit(db, user=user, action="member.create", entity_type="member", entity_id=m.id, member_id=m.id,
          description=f"{user.name} added new member {m.full_name} ({m.member_code})", new={**v, "member_code": m.member_code})
    create_notification(db, type="member_added", member_id=m.id, notify_date=today(), title="New member added",
                        message=f"{m.full_name} ({m.member_code}) joined.")
    db.commit()
    return member_dict(m)


@router.put("/{mid}")
async def update_member(mid: int, request: Request, user: User = Depends(current_user), db: Session = Depends(get_db)):
    b = await body(request)
    m = db.get(Member, mid)
    if not m:
        raise not_found("Member")
    v = validate(db, {"status": m.status, **b}, m)
    if v["status"] == "suspended" and m.status != "suspended" and user.role not in ADMINS:
        raise bad_request("Staff cannot suspend members")
    if "photo" in b:
        v["photo_path"] = None if b["photo"] is None else save_photo(b["photo"], m.member_code) or m.photo_path
    old, new = diff({k: getattr(m, k) for k in v}, v)
    if v["whatsapp_opt_in"] and not m.whatsapp_opt_in:
        m.whatsapp_opt_in_at = now()
    elif not v["whatsapp_opt_in"]:
        m.whatsapp_opt_in_at = None
    for k, val in v.items():
        setattr(m, k, val)
    if new:
        audit(db, user=user, action="member.update", entity_type="member", entity_id=mid, member_id=mid,
              description=f"{user.name} updated member {m.full_name} ({', '.join(new)})", old=old, new=new)
    db.commit()
    return member_dict(m)


@router.patch("/{mid}/status")
async def set_status(mid: int, request: Request, user: User = Depends(current_user), db: Session = Depends(get_db)):
    """Activate / deactivate / suspend. No hard deletes: history must be kept."""
    b = await body(request)
    m = db.get(Member, mid)
    if not m:
        raise not_found("Member")
    e = {}
    status = one_of(e, "status", b.get("status"), STATUSES, "Status")
    require_valid(e)
    if status == "suspended" and user.role not in ADMINS:
        raise bad_request("Only admins can suspend members")
    if status != m.status:
        reason = opt(b.get("reason"))
        audit(db, user=user, action="member.status", entity_type="member", entity_id=mid, member_id=mid,
              description=f"{user.name} changed {m.full_name}'s status from {m.status} to {status}{f' ({reason})' if reason else ''}",
              old={"status": m.status}, new={"status": status, "reason": reason})
        m.status = status
        db.commit()
    return member_dict(m)
