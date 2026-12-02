from datetime import timedelta

from fastapi import APIRouter, Depends, Request
from sqlalchemy.orm import Session

from ..db import get_db
from ..errors import bad_request, conflict, not_found, require_valid
from ..models import GymPlan, Member, Membership, Payment, User
from ..security import current_user, require_admin
from ..services.audit import audit
from ..services.membership import Ctx, latest_membership, latest_memberships, member_dues, ms_dict
from ..services.notifications import payment_notifications
from ..utils.dates import calc_expiry, fmt, parse_date, today
from ..utils.validation import check_date, inr, is_money, money, opt
from .common import body
from .payments_core import METHOD_LABEL, next_payment_code, raise_if_duplicate_ref, validate_payment

router = APIRouter()


@router.get("/calculate")
def calculate(planId: int, startDate: str | None = None, memberId: int | None = None, db: Session = Depends(get_db),
              _: User = Depends(current_user)):
    """Suggested start date (day after the current plan ends) + calculated expiry."""
    plan = db.get(GymPlan, planId)
    if not plan:
        raise not_found("Plan")
    start = parse_date(startDate)
    if not start:
        lm = latest_membership(db, memberId) if memberId else None
        start = lm.expiry_date + timedelta(days=1) if lm and lm.expiry_date >= today() else today()
    return {"startDate": start, "expiryDate": calc_expiry(start, plan.duration_value, plan.duration_unit), "price": plan.price}


@router.post("", status_code=201)
async def assign(request: Request, user: User = Depends(current_user), db: Session = Depends(get_db)):
    """Assign a plan / renew. Always INSERTs a new membership row: previous
    memberships and their payments are never modified."""
    b = await body(request)
    e = {}
    member = db.get(Member, int(b["memberId"])) if str(b.get("memberId") or "").isdigit() else None
    if not member:
        e["memberId"] = "Select a member"
    elif member.status != "active":
        e["memberId"] = f"Member is {member.status}. Activate the member first."
    plan = db.get(GymPlan, int(b["planId"])) if str(b.get("planId") or "").isdigit() else None
    if not plan:
        e["planId"] = "Select a plan"
    elif plan.status != "active":
        e["planId"] = "This plan is inactive"
    start = check_date(e, "startDate", b.get("startDate"), "Start date")
    if start and "startDate" not in e:
        if start < today() - timedelta(days=365):
            e["startDate"] = "Start date is too far in the past"
        elif start > today() + timedelta(days=365):
            e["startDate"] = "Start date is too far in the future"
    discount = b.get("discount") if b.get("discount") not in (None, "") else 0
    if not is_money(discount):
        e["discount"] = "Enter a valid discount"
    elif plan and float(discount) > plan.price:
        e["discount"] = "Discount cannot exceed the plan price"
    require_valid(e)

    calculated = calc_expiry(start, plan.duration_value, plan.duration_unit)
    expiry = calculated
    manual = b.get("expiryDate")
    if manual:
        md = parse_date(manual)
        if not md:
            e["expiryDate"] = "Expiry date must be a valid date"
        elif md < start:
            e["expiryDate"] = "Expiry date cannot be before the start date"
        else:
            expiry = md
    final = money(plan.price - money(discount))
    pay = validate_payment(db, b.get("payment") or {}, final, e, "payment.")
    raise_if_duplicate_ref(e)
    require_valid(e)

    if not b.get("allowOverlap"):
        ov = db.query(Membership).filter(Membership.member_id == member.id, Membership.is_cancelled.is_(False),
                                         Membership.start_date <= expiry, Membership.expiry_date >= start).first()
        if ov:
            raise conflict(f"{member.full_name} already has {ov.plan_name} from {fmt(ov.start_date)} to {fmt(ov.expiry_date)}, "
                           f"which overlaps this period. Suggested start: {fmt(ov.expiry_date + timedelta(days=1))}.", code="OVERLAP")

    prev = latest_membership(db, member.id)
    ms = Membership(member_id=member.id, plan_id=plan.id, plan_name=plan.name, duration_value=plan.duration_value,
                    duration_unit=plan.duration_unit, start_date=start, expiry_date=expiry, expiry_overridden=expiry != calculated,
                    price=plan.price, discount=money(discount), final_amount=final, is_renewal=prev is not None,
                    notes=opt(b.get("notes")), created_by=user.id)
    db.add(ms)
    db.flush()
    p = Payment(payment_code=next_payment_code(db), member_id=member.id, membership_id=ms.id, plan_name=plan.name, amount=plan.price,
                discount=money(discount), final_amount=final, amount_paid=pay["amount_paid"], payment_method=pay["method"],
                payment_date=pay["date"], transaction_ref=pay["transaction_ref"], status=pay["status"], notes=pay["notes"], created_by=user.id)
    db.add(p)
    db.flush()
    change = f" (changed plan from {prev.plan_name} to {plan.name})" if prev and prev.plan_name != plan.name else ""
    audit(db, user=user, action="membership.renew" if prev else "membership.assign", entity_type="membership", entity_id=ms.id,
          member_id=member.id,
          description=f"{user.name} {'renewed' if prev else 'assigned'} {plan.name} for {member.full_name}{change}: {fmt(start)} – {fmt(expiry)}",
          old={"plan": prev.plan_name, "expiry_date": prev.expiry_date} if prev else None,
          new={"plan": plan.name, "start_date": start, "expiry_date": expiry, "final_amount": final, "expiry_overridden": expiry != calculated})
    if pay["amount_paid"] > 0:
        audit(db, user=user, action="payment.create", entity_type="payment", entity_id=p.id, member_id=member.id,
              description=f"{user.name} recorded {inr(pay['amount_paid'])} payment ({METHOD_LABEL.get(pay['method'], '-')}) from {member.full_name}",
              new={"payment_code": p.payment_code, **pay})
    payment_notifications(db, p, member, pay["status"], final - pay["amount_paid"], pay["amount_paid"], pay["date"])
    db.commit()
    return ms_dict(ms, Ctx(db))


@router.patch("/{msid}")
async def adjust_expiry(msid: int, request: Request, user: User = Depends(require_admin), db: Session = Depends(get_db)):
    """Manual expiry adjustment; the original value is kept in the audit log."""
    ms = db.get(Membership, msid)
    if not ms:
        raise not_found("Membership")
    if ms.is_cancelled:
        raise bad_request("Cancelled memberships cannot be edited")
    b = await body(request)
    e = {}
    d = check_date(e, "expiryDate", b.get("expiryDate"), "Expiry date")
    if d and "expiryDate" not in e and d < ms.start_date:
        e["expiryDate"] = "Expiry date cannot be before the start date"
    reason = opt(b.get("reason"))
    if not reason:
        e["reason"] = "Please give a reason for the change"
    require_valid(e)
    audit(db, user=user, action="membership.expiry_change", entity_type="membership", entity_id=msid, member_id=ms.member_id,
          description=f"{user.name} changed {ms.member.full_name}'s {ms.plan_name} expiry from {fmt(ms.expiry_date)} to {fmt(d)} ({reason})",
          old={"expiry_date": ms.expiry_date}, new={"expiry_date": d, "reason": reason})
    ms.expiry_date, ms.expiry_overridden = d, True
    db.commit()
    return ms_dict(ms, Ctx(db))


@router.post("/{msid}/cancel")
async def cancel(msid: int, request: Request, user: User = Depends(require_admin), db: Session = Depends(get_db)):
    """Cancel (e.g. assigned by mistake). The record stays in history."""
    ms = db.get(Membership, msid)
    if not ms:
        raise not_found("Membership")
    reason = opt((await body(request)).get("reason"))
    if not reason:
        raise bad_request("Please give a reason for cancelling", {"reason": "Reason is required"})
    ms.is_cancelled = True
    audit(db, user=user, action="membership.cancel", entity_type="membership", entity_id=msid, member_id=ms.member_id,
          description=f"{user.name} cancelled {ms.member.full_name}'s {ms.plan_name} membership ({reason})",
          old={"is_cancelled": False}, new={"is_cancelled": True, "reason": reason})
    db.commit()
    return {"ok": True}


@router.get("/expiry")
def expiry_lists(category: str = "expiring", days: int = 7, db: Session = Depends(get_db), _: User = Depends(current_user)):
    t = today()
    days = min(365, max(1, days))
    members = {m.id: m for m in db.query(Member).filter(Member.status == "active").all()}
    latest = latest_memberships(db, members.keys())
    dues = member_dues(db, members.keys())
    preds = {
        "expiring": lambda ms: ms.start_date <= t and t <= ms.expiry_date <= t + timedelta(days=days),
        "expired": lambda ms: ms.expiry_date < t,
        "active": lambda ms: ms.start_date <= t <= ms.expiry_date,
        "upcoming": lambda ms: ms.start_date > t,
    }
    pred = preds.get(category, preds["expiring"])
    rows = [{"member_id": mid, "member_code": members[mid].member_code, "full_name": members[mid].full_name,
             "phone": members[mid].phone, "photo_path": members[mid].photo_path, "membership_id": ms.id, "plan_name": ms.plan_name,
             "start_date": ms.start_date, "expiry_date": ms.expiry_date, "days_remaining": (ms.expiry_date - t).days,
             "pending": dues[mid]["pending"]} for mid, ms in latest.items() if pred(ms)]
    rows.sort(key=lambda r: r["expiry_date"], reverse=category == "expired")
    return rows
