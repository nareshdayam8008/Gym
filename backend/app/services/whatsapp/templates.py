import re

PLACEHOLDERS = ["MemberName", "PlanName", "ExpiryDate", "GymName", "Amount", "ContactNumber"]

DEFAULT_TEMPLATES = [
    {"type": "general", "name": "Renewal Reminder (default)", "body": (
        "Hi {{MemberName}},\n\n"
        "Your *{{PlanName}}* membership at *{{GymName}}* is expiring on *{{ExpiryDate}}*.\n\n"
        "Your membership is currently due for renewal. Please renew your membership to continue your workouts without interruption.\n\n"
        "For renewal or any assistance, please contact us.\n\n"
        "Thank you,\n{{GymName}}")},
    {"type": "before_7", "name": "7 Days Before Expiry", "body":
        "Hi {{MemberName}}, your gym membership expires on {{ExpiryDate}}. Renew your membership to continue your workouts without interruption."},
    {"type": "before_3", "name": "3 Days Before Expiry", "body":
        "Hi {{MemberName}}, just a reminder that your {{PlanName}} membership expires on {{ExpiryDate}}. Please renew your membership to continue your gym access."},
    {"type": "before_1", "name": "1 Day Before Expiry", "body":
        "Hi {{MemberName}}, your {{PlanName}} membership expires tomorrow ({{ExpiryDate}}). Renew today to keep your gym access. Call {{ContactNumber}} for help."},
    {"type": "expiry_day", "name": "Expiry Day", "body":
        "Hi {{MemberName}}, your gym membership expires today ({{ExpiryDate}}). Please renew your membership to continue your gym access."},
    {"type": "after_expiry", "name": "After Expiry", "body":
        "Hi {{MemberName}}, your gym membership expired on {{ExpiryDate}}. Please renew your membership to continue your workouts. Contact us for renewal details."},
]

_PH = re.compile(r"\{\{\s*(\w+)\s*\}\}")


def render(tpl: str, values: dict) -> str:
    return _PH.sub(lambda m: values.get(m.group(1), m.group(0)), tpl)


def unknown_placeholders(tpl: str) -> list[str]:
    return [k for k in _PH.findall(tpl) if k not in PLACEHOLDERS]


def type_for_days(days: int | None) -> str:
    if days is None:
        return "general"
    if days < 0:
        return "after_expiry"
    if days == 0:
        return "expiry_day"
    if days == 1:
        return "before_1"
    if days <= 3:
        return "before_3"
    if days <= 7:
        return "before_7"
    return "general"
