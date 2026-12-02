from fastapi import APIRouter, Depends, Request
from sqlalchemy import func
from sqlalchemy.orm import Session

from ..db import get_db
from ..errors import conflict, not_found, require_valid
from ..models import GymPlan, Member, Membership, User
from ..security import current_user, require_admin
from ..services.audit import audit, diff
from ..services.membership import Ctx, latest_memberships
from ..utils.validation import is_money, money, one_of, opt, s
from .common import body

router = APIRouter()


def plan_dict(p: GymPlan, **extra):
    d = {k: getattr(p, k) for k in ("id", "name", "duration_value", "duration_unit", "price", "description", "status", "created_at", "updated_at")}
    d.update(extra)
    return d


def validate(db, b, pid=None):
    e = {}
    name = s(b.get("name"))
    if not name:
        e["name"] = "Plan name is required"
    elif len(name) > 60:
        e["name"] = "Plan name is too long"
    unit = one_of(e, "duration_unit", b.get("duration_unit"), ("days", "months"), "Duration unit")
    try:
        dv = int(str(b.get("duration_value")))
    except ValueError:
        dv = 0
    if dv <= 0:
        e["duration_value"] = "Duration must be a whole number greater than 0"
    elif unit == "months" and dv > 60:
        e["duration_value"] = "Duration cannot exceed 60 months"
    elif unit == "days" and dv > 1825:
        e["duration_value"] = "Duration cannot exceed 1825 days"
    if b.get("price") in (None, "") or not is_money(b.get("price")):
        e["price"] = "Enter a valid price (0 or more)"
    status = one_of(e, "status", b.get("status") or "active", ("active", "inactive"), "Status")
    require_valid(e)
    if db.query(GymPlan).filter(func.lower(GymPlan.name) == name.lower(), GymPlan.id != (pid or -1)).first():
        raise conflict("A plan with this name already exists", {"name": "Duplicate plan name"})
    return {"name": name, "duration_value": dv, "duration_unit": unit, "price": money(b["price"]),
            "description": opt(b.get("description")), "status": status}


@router.get("")
def list_plans(status: str | None = None, db: Session = Depends(get_db), _: User = Depends(current_user)):
    c = Ctx(db)
    active_ids = {m.id for m in db.query(Member).filter(Member.status == "active")}
    latest = latest_memberships(db, active_ids)
    totals = dict(db.query(Membership.plan_id, func.count()).group_by(Membership.plan_id).all())
    q = db.query(GymPlan)
    if status:
        q = q.filter(GymPlan.status == status)
    plans = sorted(q.all(), key=lambda p: (p.status, p.duration_unit != "months", p.duration_value, p.name))
    return [plan_dict(p, active_members=sum(1 for ms in latest.values() if ms.plan_id == p.id and ms.start_date <= c.today <= ms.expiry_date),
                      total_memberships=totals.get(p.id, 0)) for p in plans]


@router.post("", status_code=201)
async def create_plan(request: Request, user: User = Depends(require_admin), db: Session = Depends(get_db)):
    v = validate(db, await body(request))
    p = GymPlan(**v)
    db.add(p)
    db.flush()
    audit(db, user=user, action="plan.create", entity_type="plan", entity_id=p.id, description=f"{user.name} created plan {p.name} (₹{p.price:g})", new=v)
    db.commit()
    return plan_dict(p)


@router.put("/{pid}")
async def update_plan(pid: int, request: Request, user: User = Depends(require_admin), db: Session = Depends(get_db)):
    p = db.get(GymPlan, pid)
    if not p:
        raise not_found("Plan")
    b = await body(request)
    v = validate(db, {"status": p.status, **b}, pid)
    old, new = diff({k: getattr(p, k) for k in v}, v)
    oldp = p.price
    # Existing memberships/payments keep their own snapshot of price & duration.
    for k, val in v.items():
        setattr(p, k, val)
    if new:
        audit(db, user=user, action="plan.update", entity_type="plan", entity_id=pid, old=old, new=new,
              description=f"{user.name} updated plan {p.name}" + (f" (price ₹{oldp:g} → ₹{p.price:g})" if "price" in new else ""))
    db.commit()
    return plan_dict(p)


@router.patch("/{pid}/status")
async def plan_status(pid: int, request: Request, user: User = Depends(require_admin), db: Session = Depends(get_db)):
    p = db.get(GymPlan, pid)
    if not p:
        raise not_found("Plan")
    e = {}
    st = one_of(e, "status", (await body(request)).get("status"), ("active", "inactive"), "Status")
    require_valid(e)
    audit(db, user=user, action="plan.status", entity_type="plan", entity_id=pid, old={"status": p.status}, new={"status": st},
          description=f"{user.name} {'activated' if st == 'active' else 'deactivated'} plan {p.name}")
    p.status = st
    db.commit()
    return plan_dict(p)


@router.delete("/{pid}")
def delete_plan(pid: int, user: User = Depends(require_admin), db: Session = Depends(get_db)):
    p = db.get(GymPlan, pid)
    if not p:
        raise not_found("Plan")
    used = db.query(Membership).filter(Membership.plan_id == pid).count()
    if used:
        raise conflict(f"This plan is used by {used} membership record(s) and cannot be deleted. Deactivate it instead.")
    audit(db, user=user, action="plan.delete", entity_type="plan", entity_id=pid, description=f"{user.name} deleted plan {p.name}", old=plan_dict(p))
    db.delete(p)
    db.commit()
    return {"ok": True}
