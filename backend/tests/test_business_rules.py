"""Run: .venv/bin/pytest -q   (temporary database, no network)"""
from datetime import date

from app.db import SessionLocal
from app.models import Notification, WhatsAppMessage
from app.services.app_settings import save_settings
from app.services.notifications import generate_expiry_notifications
from app.services.whatsapp.service import whatsapp_service
from app.utils.dates import calc_expiry
from app.utils.validation import inr, normalize_phone

S = {}


def test_expiry_calculation():
    assert calc_expiry(date(2026, 12, 10), 3, "months") == date(2027, 3, 9)
    assert calc_expiry(date(2026, 12, 1), 1, "months") == date(2026, 12, 31)
    assert calc_expiry(date(2027, 1, 31), 1, "months") == date(2027, 2, 28)
    assert calc_expiry(date(2028, 1, 31), 1, "months") == date(2028, 2, 29)
    assert calc_expiry(date(2026, 12, 2), 12, "months") == date(2027, 12, 1)
    assert calc_expiry(date(2026, 12, 2), 15, "days") == date(2026, 12, 16)


def test_phone_and_money_formatting():
    assert normalize_phone("+91 98765 43210") == "9876543210"
    assert normalize_phone("09876543210") == "9876543210"
    assert normalize_phone("12345") is None
    assert normalize_phone("+14155552671") == "+14155552671"
    assert inr(111400) == "₹1,11,400"
    assert inr(2700) == "₹2,700"


def test_member_validation_and_duplicates(client):
    r = client.post("/api/members", json={"full_name": "", "phone": "12", "email": "x", "joining_date": ""})
    assert r.status_code == 400
    assert {"full_name", "phone", "email", "joining_date"} <= set(r.json()["details"])
    r = client.post("/api/members", json={"full_name": "Rahul Kumar", "phone": "9876543210", "joining_date": "2026-09-01", "whatsapp_opt_in": True})
    assert r.status_code == 201 and r.json()["member_code"] == "GYM0001"
    S["member"] = r.json()["id"]
    assert client.post("/api/members", json={"full_name": "Other", "phone": "+91 98765 43210", "joining_date": "2026-09-01"}).status_code == 409


def test_plan_validation(client):
    assert client.post("/api/plans", json={"name": "Bad", "duration_value": 0, "duration_unit": "months", "price": 10}).status_code == 400
    r = client.post("/api/plans", json={"name": "1 Month", "duration_value": 1, "duration_unit": "months", "price": 1000})
    assert r.status_code == 201
    S["plan"] = r.json()["id"]


def test_payment_validation(client):
    r = client.post("/api/memberships", json={"memberId": S["member"], "planId": S["plan"], "startDate": "2026-11-01",
                                              "payment": {"status": "paid", "method": "upi", "date": "2026-11-01"}})
    assert r.status_code == 400 and "payment.transactionRef" in r.json()["details"]
    r = client.post("/api/memberships", json={"memberId": S["member"], "planId": S["plan"], "startDate": "2026-11-01",
                                              "payment": {"status": "paid", "method": "cash", "date": "2027-01-01"}})
    assert r.status_code == 400 and "payment.date" in r.json()["details"]


def test_renewal_keeps_history_and_price_snapshot(client):
    r = client.post("/api/memberships", json={"memberId": S["member"], "planId": S["plan"], "startDate": "2026-11-01",
                                              "payment": {"status": "paid", "method": "cash", "date": "2026-11-01"}})
    assert r.status_code == 201, r.text
    assert r.json()["expiry_date"] == "2026-11-30" and r.json()["state"] == "expired"
    client.put(f"/api/plans/{S['plan']}", json={"name": "1 Month", "duration_value": 1, "duration_unit": "months", "price": 1200})
    r2 = client.post("/api/memberships", json={"memberId": S["member"], "planId": S["plan"], "startDate": "2026-12-01",
                                               "payment": {"status": "partial", "amountPaid": 500, "method": "upi",
                                                           "transactionRef": "UPI-001", "date": "2026-12-01"}})
    assert r2.status_code == 201 and r2.json()["is_renewal"]
    d = client.get(f"/api/members/{S['member']}").json()
    assert len(d["memberships"]) == 2
    assert d["memberships"][1]["final_amount"] == 1000   # old price kept
    assert d["memberships"][0]["final_amount"] == 1200
    assert d["current"]["id"] == r2.json()["id"] and d["current"]["state"] == "active"
    assert len(d["payments"]) == 2
    assert d["summary"]["total_paid"] == 1500 and d["summary"]["pending"] == 700
    # duplicate transaction reference (case-insensitive)
    r3 = client.post("/api/payments", json={"memberId": S["member"], "membershipId": r2.json()["id"], "amount": 700,
                                            "status": "paid", "method": "upi", "transactionRef": "upi-001", "date": "2026-12-02"})
    assert r3.status_code == 409


def test_overlap_requires_confirmation(client):
    r = client.post("/api/memberships", json={"memberId": S["member"], "planId": S["plan"], "startDate": "2026-12-15",
                                              "payment": {"status": "pending", "date": "2026-12-02"}})
    assert r.status_code == 409 and r.json()["code"] == "OVERLAP"


def test_expiry_notifications_not_duplicated(client):
    m2 = client.post("/api/members", json={"full_name": "Suresh", "phone": "9123456780", "joining_date": "2026-11-01", "whatsapp_opt_in": True}).json()
    client.post("/api/memberships", json={"memberId": m2["id"], "planId": S["plan"], "startDate": "2026-11-08",
                                          "payment": {"status": "paid", "method": "cash", "date": "2026-11-08"}})
    db = SessionLocal()
    generate_expiry_notifications(db)
    generate_expiry_notifications(db)  # expires 07-Dec -> 5 days -> reminder_7, once
    types = [n.type for n in db.query(Notification).filter(Notification.member_id == m2["id"], Notification.type.like("reminder_%"))]
    db.close()
    assert types == ["reminder_7"]


def test_auto_whatsapp_once_per_membership_and_type(client):
    db = SessionLocal()
    save_settings(db, {"whatsapp_auto_enabled": True})
    a = whatsapp_service.run_automatic_reminders(db)
    b = whatsapp_service.run_automatic_reminders(db)
    msgs = db.query(WhatsAppMessage).filter(WhatsAppMessage.trigger_source == "auto").all()
    db.close()
    assert a["sent"] >= 1 and b["sent"] == 0
    assert all(m.message_type == "before_7" and m.status == "sent" for m in msgs)


def test_manual_resend_needs_confirmation_and_consent(client):
    due = client.get("/api/whatsapp/due").json()
    mid = next(d["member_id"] for d in due if d["reminder_status"] == "sent")
    r = client.post("/api/whatsapp/send", json={"memberId": mid})
    assert r.status_code == 409 and r.json()["code"] == "ALREADY_SENT"
    m3 = client.post("/api/members", json={"full_name": "No Consent", "phone": "9000000001", "joining_date": "2026-11-01"}).json()
    r = client.post("/api/whatsapp/send", json={"memberId": m3["id"]})
    assert r.status_code == 400 and "consent" in r.json()["error"]


def test_roles(client):
    client.post("/api/users", json={"name": "Desk", "email": "desk@gym.local", "role": "staff", "password": "Desk1234"})
    tok = client.post("/api/auth/login", json={"email": "desk@gym.local", "password": "Desk1234"}).json()["token"]
    h = {"Authorization": f"Bearer {tok}"}
    assert client.get("/api/reports/revenue", headers=h).status_code == 403
    assert client.put("/api/settings", json={"gym_name": "X"}, headers=h).status_code == 403
    assert client.post("/api/plans", json={}, headers=h).status_code == 403
    assert client.get("/api/members", headers=h).status_code == 200


def test_reports_export(client):
    for fmt, ctype in (("csv", "text/csv"), ("xlsx", "spreadsheetml"), ("pdf", "application/pdf")):
        r = client.get(f"/api/reports/revenue?format={fmt}")
        assert r.status_code == 200 and ctype in r.headers["content-type"] and len(r.content) > 100


def test_dashboard_and_audit(client):
    d = client.get("/api/dashboard").json()
    assert d["cards"]["total_members"] == 3 and len(d["charts"]["revenue"]) == 12
    actions = {a["action"] for a in client.get("/api/audit?pageSize=200").json()["data"]}
    assert {"member.create", "plan.create", "plan.update", "membership.assign", "membership.renew", "payment.create"} <= actions
