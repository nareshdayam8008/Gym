"""Shared payment validation for membership assignment and the Payments API."""
import re

from sqlalchemy import func
from sqlalchemy.orm import Session

from ..errors import conflict
from ..models import Payment
from ..utils.dates import today
from ..utils.validation import check_date, is_money, money, one_of, opt

METHODS = ("cash", "upi", "card", "bank_transfer", "other")
PAY_STATUSES = ("paid", "partial", "pending", "failed", "refunded")
METHOD_LABEL = {"cash": "Cash", "upi": "UPI", "card": "Card", "bank_transfer": "Bank Transfer", "other": "Other"}


def validate_payment(db: Session, b: dict, final_amount: float, e: dict, prefix="", existing_id=None) -> dict:
    f = lambda k: prefix + k
    status = one_of(e, f("status"), b.get("status"), PAY_STATUSES, "Payment status")
    needs_method = status in ("paid", "partial", "refunded")
    method = one_of(e, f("method"), b.get("method"), METHODS, "Payment method", required=needs_method)
    d = check_date(e, f("date"), b.get("date"), "Payment date")
    if d and f("date") not in e and d > today():
        e[f("date")] = "Payment date cannot be in the future"
    paid = 0.0
    if status in ("paid", "refunded"):
        paid = final_amount
    if status == "partial":
        ap = b.get("amountPaid")
        if not is_money(ap) or float(ap) <= 0:
            e[f("amountPaid")] = "Enter the amount received"
        elif float(ap) >= final_amount:
            e[f("amountPaid")] = "Partial amount must be less than the final amount (use status Paid instead)"
        else:
            paid = money(ap)
    ref = opt(b.get("transactionRef"))
    if ref:
        if not re.fullmatch(r"[A-Za-z0-9\-_/#. ]{3,50}", ref):
            e[f("transactionRef")] = "Reference must be 3–50 letters/numbers"
        else:
            dup = db.query(Payment).filter(func.lower(Payment.transaction_ref) == ref.lower(), Payment.id != (existing_id or -1)).first()
            if dup:
                e[f("transactionRef")] = f"This reference is already used by payment {dup.payment_code}"
    elif status in ("paid", "partial") and method in ("upi", "card", "bank_transfer"):
        e[f("transactionRef")] = "Transaction reference is required for UPI, card and bank transfer payments"
    return {"status": status, "method": method, "date": d, "amount_paid": paid, "transaction_ref": ref, "notes": opt(b.get("notes"))}


def raise_if_duplicate_ref(e: dict):
    k = next((k for k in e if k.endswith("transactionRef") and "already used" in e[k]), None)
    if k:
        raise conflict(e[k], e)


def validate_amounts(b: dict, e: dict):
    if b.get("amount") in (None, "") or not is_money(b.get("amount")):
        e["amount"] = "Enter a valid amount"
    if b.get("discount") not in (None, "") and not is_money(b.get("discount")):
        e["discount"] = "Enter a valid discount"
    amount = money(b.get("amount") or 0) if "amount" not in e else 0
    discount = money(b.get("discount") or 0) if "discount" not in e else 0
    if "amount" not in e and "discount" not in e and discount > amount:
        e["discount"] = "Discount cannot exceed the amount"
    if "amount" not in e and amount > 10_000_000:
        e["amount"] = "Amount looks too large"
    return amount, discount, money(amount - discount)


def next_payment_code(db: Session) -> str:
    n = (db.query(func.max(Payment.id)).scalar() or 0) + 1
    return f"PAY{n:05d}"
