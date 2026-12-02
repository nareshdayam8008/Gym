from fastapi import APIRouter, Depends, Request
from sqlalchemy import or_
from sqlalchemy.orm import Session

from ..db import get_db
from ..errors import bad_request, not_found, require_valid
from ..models import Member, Membership, Notification, Payment, User, now
from ..security import current_user
from ..services.audit import audit, diff
from ..services.membership import membership_due, paid_by_membership
from ..services.notifications import payment_notifications
from ..utils.dates import parse_date
from ..utils.validation import inr, opt
from .common import body, page_params
from .members import payment_dict
from .payments_core import METHOD_LABEL, next_payment_code, raise_if_duplicate_ref, validate_amounts, validate_payment

router = APIRouter()


@router.get("")
def list_payments(request: Request, db: Session = Depends(get_db), _: User = Depends(current_user)):
    q = request.query_params
    page, size, off = page_params(q, 15)
    query = db.query(Payment, Member).join(Member, Member.id == Payment.member_id)
    if q.get("q"):
        like = f"%{q['q'].strip()}%"
        query = query.filter(or_(Member.full_name.ilike(like), Member.phone.like(like), Member.member_code.ilike(like),
                                 Payment.payment_code.ilike(like), Payment.transaction_ref.ilike(like)))
    if q.get("status"):
        query = query.filter(Payment.status == q["status"])
    if q.get("method"):
        query = query.filter(Payment.payment_method == q["method"])
    if parse_date(q.get("from")):
        query = query.filter(Payment.payment_date >= parse_date(q["from"]))
    if parse_date(q.get("to")):
        query = query.filter(Payment.payment_date <= parse_date(q["to"]))
    if q.get("memberId"):
        query = query.filter(Payment.member_id == int(q["memberId"]))
    rows = query.order_by(Payment.payment_date.desc(), Payment.id.desc()).all()
    collected = sum(p.amount_paid for p, _ in rows if p.status in ("paid", "partial"))
    data = [payment_dict(p, full_name=m.full_name, member_code=m.member_code, phone=m.phone) for p, m in rows[off:off + size]]
    return {"data": data, "total": len(rows), "collected": round(collected, 2), "page": page, "pageSize": size}


@router.get("/outstanding")
def outstanding(db: Session = Depends(get_db), _: User = Depends(current_user)):
    """Memberships with an outstanding balance."""
    mss = db.query(Membership, Member).join(Member, Member.id == Membership.member_id).filter(Membership.is_cancelled.is_(False)).all()
    paid = paid_by_membership(db)
    out = []
    for ms, m in mss:
        due = round(ms.final_amount - paid.get(ms.id, 0.0), 2)
        if due > 0.009:
            out.append({"membership_id": ms.id, "final_amount": ms.final_amount, "paid": paid.get(ms.id, 0.0), "due": due,
                        "plan_name": ms.plan_name, "start_date": ms.start_date, "expiry_date": ms.expiry_date,
                        "member_id": m.id, "full_name": m.full_name, "member_code": m.member_code, "phone": m.phone})
    return sorted(out, key=lambda r: r["start_date"], reverse=True)


@router.post("", status_code=201)
async def create_payment(request: Request, user: User = Depends(current_user), db: Session = Depends(get_db)):
    """With membershipId it settles that membership's balance; without, it's a
    standalone charge (e.g. a personal-training add-on)."""
    b = await body(request)
    e = {}
    member = db.get(Member, int(b["memberId"])) if str(b.get("memberId") or "").isdigit() else None
    if not member:
        e["memberId"] = "Select a member"
    ms = None
    if b.get("membershipId"):
        ms = db.query(Membership).filter(Membership.id == int(b["membershipId"]), Membership.member_id == (member.id if member else -1)).first()
        if not ms:
            e["membershipId"] = "Membership not found for this member"
    amount, discount, final = validate_amounts(b, e)
    if ms and "amount" not in e:
        due = membership_due(db, ms)
        if final > due + 0.001:
            e["amount"] = f"Amount exceeds the outstanding balance of {inr(due)}"
    if "amount" not in e and final <= 0:
        e["amount"] = "Final amount must be greater than 0"
    pay = validate_payment(db, b, final, e)
    raise_if_duplicate_ref(e)
    require_valid(e)
    p = Payment(payment_code=next_payment_code(db), member_id=member.id, membership_id=ms.id if ms else None,
                plan_name=ms.plan_name if ms else opt(b.get("planName")), amount=amount, discount=discount, final_amount=final,
                amount_paid=pay["amount_paid"], payment_method=pay["method"], payment_date=pay["date"],
                transaction_ref=pay["transaction_ref"], status=pay["status"], notes=pay["notes"], created_by=user.id)
    db.add(p)
    db.flush()
    audit(db, user=user, action="payment.create", entity_type="payment", entity_id=p.id, member_id=member.id,
          description=f"{user.name} recorded {inr(pay['amount_paid'] or final)} {pay['status']} payment"
                      + (f" ({METHOD_LABEL[pay['method']]})" if pay["method"] else "") + f" for {member.full_name}",
          new={"payment_code": p.payment_code, "amount": amount, "discount": discount, "final": final, **pay})
    # Membership balances are derived, so only standalone charges raise their own "pending" notification.
    payment_notifications(db, p, member, pay["status"], 0 if ms else final - pay["amount_paid"], pay["amount_paid"], pay["date"])
    db.commit()
    return payment_dict(p)


@router.put("/{pid}")
async def update_payment(pid: int, request: Request, user: User = Depends(current_user), db: Session = Depends(get_db)):
    """Update status/details (Pending -> Paid, Refunded...). Payments are never deleted."""
    p = db.get(Payment, pid)
    if not p:
        raise not_found("Payment")
    b = await body(request)
    if user.role == "staff" and (p.status == "refunded" or b.get("status") == "refunded"):
        raise bad_request("Only admins can process refunds")
    e = {}
    if p.membership_id and p.status not in ("paid", "partial") and b.get("status") == "paid":
        due = membership_due(db, db.get(Membership, p.membership_id))
        if p.final_amount > due + 0.001:
            e["status"] = f"Only {inr(due)} is outstanding on this membership. Record a partial payment instead."
    pay = validate_payment(db, {"date": p.payment_date.isoformat(), **b}, p.final_amount, e, existing_id=pid)
    raise_if_duplicate_ref(e)
    require_valid(e)
    nxt = {"status": pay["status"], "amount_paid": pay["amount_paid"], "payment_method": pay["method"],
           "payment_date": pay["date"], "transaction_ref": pay["transaction_ref"], "notes": pay["notes"]}
    old, new = diff({k: getattr(p, k) for k in nxt}, nxt)
    was = p.status
    for k, v in nxt.items():
        setattr(p, k, v)
    member = db.get(Member, p.member_id)
    if new:
        audit(db, user=user, action="payment.update", entity_type="payment", entity_id=pid, member_id=p.member_id, old=old, new=new,
              description=f"{user.name} updated payment {p.payment_code} for {member.full_name}" + (f" ({was} → {p.status})" if "status" in new else ""))
    if was != p.status and p.status in ("paid", "partial"):
        payment_notifications(db, p, member, "paid", 0, p.amount_paid, p.payment_date)
        if p.status == "paid":
            for n in db.query(Notification).filter(Notification.payment_id == pid, Notification.type == "payment_pending"):
                n.is_read, n.read_at = True, now()
    db.commit()
    return payment_dict(p)
