import re

from ..utils.dates import parse_date


def s(v) -> str:
    return v.strip() if isinstance(v, str) else ("" if v is None else str(v).strip())


def opt(v) -> str | None:
    x = s(v)
    return x or None


def normalize_phone(v) -> str | None:
    """Indian mobiles are stored as 10 digits (so +91/0 prefixes can't create
    duplicates); other numbers in +E.164 form."""
    raw = re.sub(r"[\s\-().]", "", s(v))
    if not raw:
        return None
    m = re.fullmatch(r"(?:\+?91|0)?([6-9]\d{9})", raw)
    if m:
        return m.group(1)
    if re.fullmatch(r"\+[1-9]\d{7,14}", raw):
        return raw
    return None


def is_email(v: str) -> bool:
    return bool(re.fullmatch(r"[^\s@]+@[^\s@]+\.[^\s@]{2,}", v))


def is_money(v) -> bool:
    if isinstance(v, bool):
        return False
    if isinstance(v, (int, float)):
        return v >= 0 and v == v and v != float("inf")
    return bool(re.fullmatch(r"\d+(\.\d{1,2})?", s(v)))


def money(v) -> float:
    return round(float(v or 0), 2)


def check_date(errors: dict, field: str, v, label: str, required=True):
    if v is None or (isinstance(v, str) and not v.strip()):
        if required:
            errors[field] = f"{label} is required"
        return None
    d = parse_date(v)
    if not d:
        errors[field] = f"{label} must be a valid date"
    return d


def one_of(errors: dict, field: str, v, allowed, label: str, required=True):
    x = s(v)
    if not x:
        if required:
            errors[field] = f"{label} is required"
        return None
    if x not in allowed:
        errors[field] = f"{label} must be one of: {', '.join(allowed)}"
        return None
    return x


def inr(n) -> str:
    """Indian digit grouping: ₹1,11,400"""
    n = round(float(n or 0), 2)
    neg, n = n < 0, abs(n)
    whole, frac = int(n), round(n - int(n), 2)
    s3 = str(whole)
    if len(s3) > 3:
        head, tail = s3[:-3], s3[-3:]
        parts = []
        while len(head) > 2:
            parts.insert(0, head[-2:])
            head = head[:-2]
        if head:
            parts.insert(0, head)
        s3 = ",".join(parts) + "," + tail
    out = "₹" + s3 + (f"{frac:.2f}"[1:] if frac else "")
    return "-" + out if neg else out
