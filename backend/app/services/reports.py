from collections import defaultdict
from datetime import date, timedelta

from sqlalchemy.orm import Session

from ..models import Member, Membership, Payment
from ..utils.dates import MONTHS, fmt, today
from ..utils.validation import inr
from .membership import latest_memberships, member_dues

METHOD = {"cash": "Cash", "upi": "UPI", "card": "Card", "bank_transfer": "Bank Transfer", "other": "Other"}


def _cols(*pairs, money=()):
    return [{"key": k, "label": l, "money": k in money} for k, l in pairs]


def membership_report(db: Session, frm: date, to: date):
    t = today()
    members = db.query(Member).all()
    latest = latest_memberships(db)
    active = sum(1 for m in members if m.status == "active" and m.id in latest and latest[m.id].start_date <= t <= latest[m.id].expiry_date)
    expired = sum(1 for m in members if m.status == "active" and m.id in latest and latest[m.id].expiry_date < t)
    new = sorted([m for m in members if frm <= m.joining_date <= to], key=lambda m: m.joining_date)
    ren = (db.query(Membership, Member).join(Member, Member.id == Membership.member_id)
           .filter(Membership.is_renewal.is_(True), Membership.is_cancelled.is_(False)).all())
    ren = sorted([(ms, m) for ms, m in ren if frm <= ms.created_at.date() <= to], key=lambda x: x[0].created_at)
    return {
        "title": "Membership Report", "subtitle": f"{fmt(frm)} to {fmt(to)}",
        "summary": [{"label": "Total Members", "value": len(members)}, {"label": "Active Members", "value": active},
                    {"label": "Expired Members", "value": expired},
                    {"label": "Inactive", "value": sum(m.status == "inactive" for m in members)},
                    {"label": "Suspended", "value": sum(m.status == "suspended" for m in members)},
                    {"label": "New Members (period)", "value": len(new)}, {"label": "Renewals (period)", "value": len(ren)}],
        "tables": [
            {"title": "New Members", "columns": _cols(("member_code", "Member ID"), ("full_name", "Name"), ("phone", "Phone"), ("joining_date", "Joined")),
             "rows": [{"member_code": m.member_code, "full_name": m.full_name, "phone": m.phone, "joining_date": fmt(m.joining_date)} for m in new]},
            {"title": "Renewals", "columns": _cols(("member_code", "Member ID"), ("full_name", "Name"), ("plan_name", "Plan"), ("start_date", "Start"),
                                                   ("expiry_date", "Expiry"), ("final_amount", "Amount"), money=("final_amount",)),
             "rows": [{"member_code": m.member_code, "full_name": m.full_name, "plan_name": ms.plan_name, "start_date": fmt(ms.start_date),
                       "expiry_date": fmt(ms.expiry_date), "final_amount": ms.final_amount} for ms, m in ren]},
        ],
    }


def revenue_report(db: Session, frm: date, to: date):
    pays = (db.query(Payment).filter(Payment.status.in_(("paid", "partial")), Payment.payment_date >= frm, Payment.payment_date <= to)
            .order_by(Payment.payment_date).all())

    def group(keyfn):
        g = defaultdict(lambda: {"count": 0, "revenue": 0.0})
        for p in pays:
            k = keyfn(p)
            g[k]["count"] += 1
            g[k]["revenue"] += p.amount_paid
        return g

    daily, monthly, yearly = group(lambda p: p.payment_date), group(lambda p: (p.payment_date.year, p.payment_date.month)), group(lambda p: p.payment_date.year)
    by_plan, by_method = group(lambda p: p.plan_name or "Other"), group(lambda p: p.payment_method or "other")
    pending = sum(v["pending"] for v in member_dues(db).values())
    c3 = lambda first: _cols(("period", first), ("count", "Payments"), ("revenue", "Revenue"), money=("revenue",))
    cn = lambda first: _cols(("name", first), ("count", "Payments"), ("revenue", "Revenue"), money=("revenue",))
    return {
        "title": "Revenue Report", "subtitle": f"{fmt(frm)} to {fmt(to)}",
        "summary": [{"label": "Total Revenue", "value": inr(sum(p.amount_paid for p in pays))}, {"label": "Payments", "value": len(pays)},
                    {"label": "Outstanding (all time)", "value": inr(pending)}],
        "tables": [
            {"title": "Daily Revenue", "columns": c3("Date"), "rows": [{"period": fmt(k), **v} for k, v in sorted(daily.items())]},
            {"title": "Monthly Revenue", "columns": c3("Month"), "rows": [{"period": f"{MONTHS[k[1] - 1]} {k[0]}", **v} for k, v in sorted(monthly.items())]},
            {"title": "Yearly Revenue", "columns": c3("Year"), "rows": [{"period": str(k), **v} for k, v in sorted(yearly.items())]},
            {"title": "Plan-wise Revenue", "columns": cn("Plan"), "rows": sorted([{"name": k, **v} for k, v in by_plan.items()], key=lambda r: -r["revenue"])},
            {"title": "Payment-method-wise Revenue", "columns": cn("Method"),
             "rows": sorted([{"name": METHOD.get(k, k), **v} for k, v in by_method.items()], key=lambda r: -r["revenue"])},
        ],
    }


def expiry_report(db: Session, frm: date | None = None, to: date | None = None):
    t = today()
    members = {m.id: m for m in db.query(Member).filter(Member.status == "active").all()}
    latest = latest_memberships(db, members.keys())

    def rows(pred):
        out = [(members[mid], ms) for mid, ms in latest.items() if pred(ms)]
        return [{"member_code": m.member_code, "full_name": m.full_name, "phone": m.phone, "plan_name": ms.plan_name,
                 "expiry_date": fmt(ms.expiry_date), "days": (ms.expiry_date - t).days}
                for m, ms in sorted(out, key=lambda x: x[1].expiry_date)]

    expired = rows(lambda ms: ms.expiry_date < t and (not frm or frm <= ms.expiry_date <= to))
    in7 = rows(lambda ms: t <= ms.expiry_date <= t + timedelta(days=7))
    in30 = rows(lambda ms: t <= ms.expiry_date <= t + timedelta(days=30))
    cols = _cols(("member_code", "Member ID"), ("full_name", "Name"), ("phone", "Phone"), ("plan_name", "Plan"), ("expiry_date", "Expiry"), ("days", "Days"))
    return {
        "title": "Expiry Report", "subtitle": f"As of {fmt(t)}" + (f" · expired between {fmt(frm)} and {fmt(to)}" if frm else ""),
        "summary": [{"label": "Expired", "value": len(expired)}, {"label": "Expiring within 7 days", "value": len(in7)},
                    {"label": "Expiring within 30 days", "value": len(in30)}],
        "tables": [{"title": "Expired Memberships", "columns": cols, "rows": expired},
                   {"title": "Expiring within 7 days", "columns": cols, "rows": in7},
                   {"title": "Expiring within 30 days", "columns": cols, "rows": in30}],
    }
