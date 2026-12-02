import calendar
import os
from datetime import date, datetime, timedelta
from zoneinfo import ZoneInfo

from ..config import settings

MONTHS = ["Jan", "Feb", "Mar", "Apr", "May", "Jun", "Jul", "Aug", "Sep", "Oct", "Nov", "Dec"]


def today() -> date:
    """Today in the gym's time zone (FAKE_TODAY overrides for tests)."""
    if os.environ.get("FAKE_TODAY"):
        return date.fromisoformat(os.environ["FAKE_TODAY"])
    return datetime.now(ZoneInfo(settings.timezone)).date()


def calc_expiry(start: date, value: int, unit: str) -> date:
    """Expiry = start + duration - 1 day (inclusive period).

    10-Dec-2026 + 3 months -> 09-Mar-2027. When the start day doesn't exist in
    the target month (31-Jan + 1 month) the period ends on that month's last day.
    """
    if unit == "days":
        return start + timedelta(days=value - 1)
    idx = start.month - 1 + value
    y, m = start.year + idx // 12, idx % 12 + 1
    last = calendar.monthrange(y, m)[1]
    if start.day > last:
        return date(y, m, last)
    return date(y, m, start.day) - timedelta(days=1)


def fmt(d: date | None) -> str:
    """07-Dec-2026"""
    if not d:
        return ""
    return f"{d.day:02d}-{MONTHS[d.month - 1]}-{d.year}"


def parse_date(v) -> date | None:
    if isinstance(v, date):
        return v
    if not v or not isinstance(v, str):
        return None
    try:
        return date.fromisoformat(v[:10])
    except ValueError:
        return None
