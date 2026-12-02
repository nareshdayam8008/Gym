import re
from datetime import datetime, timedelta

from sqlalchemy.exc import IntegrityError
from sqlalchemy.orm import Session

from ...config import settings
from ...db import SessionLocal
from ...errors import ApiError, bad_request, not_found
from ...models import Member, WhatsAppMessage, WhatsAppTemplate, now
from ...utils.dates import fmt, today
from ...utils.validation import inr
from ..app_settings import get_settings
from ..audit import audit
from ..membership import latest_membership, latest_memberships, membership_due
from ..notifications import create_notification
from .interface import IWhatsAppNotificationService, IWhatsAppProvider
from .providers.meta import MetaCloudProvider
from .providers.mock import MockProvider
from .providers.twilio import TwilioProvider
from .templates import DEFAULT_TEMPLATES, render, type_for_days

RANK = {"pending": 0, "sent": 1, "delivered": 2, "read": 3, "failed": -1}


def to_whatsapp_number(raw: str | None) -> str | None:
    """E.164 digits without '+', or None if not plausible."""
    if not raw:
        return None
    s = re.sub(r"[\s\-().]", "", raw)
    if s.startswith("+"):
        s = s[1:]
    elif re.fullmatch(r"0?[6-9]\d{9}", s) and settings.wa_country_code == "91":
        s = "91" + s.lstrip("0")
    elif re.fullmatch(r"\d{10}", s):
        s = settings.wa_country_code + s
    return s if re.fullmatch(r"[1-9]\d{9,14}", s) else None


class WhatsAppNotificationService(IWhatsAppNotificationService):
    def __init__(self):
        mock = MockProvider()
        mock.on_status = self._async_status
        self.providers: dict[str, IWhatsAppProvider] = {"meta": MetaCloudProvider(), "twilio": TwilioProvider(), "mock": mock}

    def _async_status(self, provider_message_id, status):
        db = SessionLocal()
        try:
            self.apply_status_update(db, provider_message_id, status)
        finally:
            db.close()

    def provider(self, db) -> IWhatsAppProvider:
        chosen = get_settings(db)["whatsapp_provider"] or settings.wa_provider
        return self.providers.get(chosen, self.providers["mock"])

    def provider_info(self, db):
        active = self.provider(db)
        base = settings.public_base_url or "(set PUBLIC_BASE_URL)"
        return {
            "active": active.name, "activeLabel": active.label, "activeReady": not active.missing_config(),
            "providers": [{"name": p.name, "label": p.label, "configured": not p.missing_config(), "missing": p.missing_config()}
                          for p in self.providers.values()],
            "webhooks": {"meta": f"{base}/api/webhooks/whatsapp/meta", "twilio": f"{base}/api/webhooks/whatsapp/twilio"},
            "metaTemplate": settings.meta_template or None,
        }

    # ---- templates
    def templates(self, db):
        saved = {t.type: t for t in db.query(WhatsAppTemplate).all()}
        return [{"type": d["type"], "name": d["name"], "body": saved[d["type"]].body if d["type"] in saved else d["body"],
                 "updated_at": saved[d["type"]].updated_at if d["type"] in saved else None} for d in DEFAULT_TEMPLATES]

    def _template(self, db, type):
        return next((t["body"] for t in self.templates(db) if t["type"] == type), DEFAULT_TEMPLATES[0]["body"])

    # ---- rules
    def _eligibility(self, db, m: Member):
        to = to_whatsapp_number(m.whatsapp_number or m.phone)
        if not to:
            return None, "Member has no valid WhatsApp/mobile number"
        if m.status != "active":
            return to, f"Member is {m.status}"
        if get_settings(db)["whatsapp_require_opt_in"] and not m.whatsapp_opt_in:
            return to, "Member has not consented (opted in) to WhatsApp messages"
        return to, None

    def _already_sent(self, db, membership_id, type):
        if not membership_id:
            return None
        w = (db.query(WhatsAppMessage).filter(WhatsAppMessage.membership_id == membership_id, WhatsAppMessage.message_type == type,
                                              WhatsAppMessage.status != "failed").order_by(WhatsAppMessage.id.desc()).first())
        return {"id": w.id, "sentAt": (w.sent_at or w.created_at).isoformat(), "status": w.status} if w else None

    def preview(self, db, member_id, type=None):
        m = db.get(Member, member_id)
        if not m:
            raise not_found("Member")
        ms = latest_membership(db, member_id)
        s = get_settings(db)
        days = (ms.expiry_date - today()).days if ms else None
        t = type or type_for_days(days)
        due = membership_due(db, ms) if ms else 0
        values = {"MemberName": m.full_name, "PlanName": ms.plan_name if ms else "gym",
                  "ExpiryDate": fmt(ms.expiry_date) if ms else "", "GymName": s["gym_name"],
                  "Amount": inr(due or (ms.final_amount if ms else 0)), "ContactNumber": s["gym_contact"]}
        to, reason = self._eligibility(db, m)
        return {"memberId": m.id, "memberName": m.full_name, "membershipId": ms.id if ms else None,
                "planName": ms.plan_name if ms else None, "expiryDate": ms.expiry_date if ms else None,
                "daysRemaining": days, "type": t, "to": to, "body": render(self._template(db, t), values),
                "eligible": reason is None, "ineligibleReason": reason, "alreadySent": self._already_sent(db, ms.id if ms else None, t)}

    def _dispatch(self, db, msg: WhatsAppMessage):
        p = self.provider(db)
        missing = p.missing_config()
        if missing:
            ok, pid, err = False, None, f"WhatsApp provider not configured (missing {', '.join(missing)})"
        else:
            r = p.send(msg.to_number, msg.content, str(msg.id))
            ok, pid, err = r.ok, r.provider_message_id, r.error
        if ok:
            msg.status, msg.provider_message_id, msg.sent_at = "sent", pid, now()
        else:
            msg.status, msg.failure_reason = "failed", err
        db.commit()
        return {"id": msg.id, "status": msg.status, **({"error": err} if not ok else {})}

    def send_to_member(self, db, member_id, type=None, body=None, user=None, force=False, trigger="manual"):
        p = self.preview(db, member_id, type)
        if not p["eligible"]:
            raise bad_request(p["ineligibleReason"])
        if p["alreadySent"] and not force:
            raise ApiError(409, f"This reminder was already sent on {fmt(datetime.fromisoformat(p['alreadySent']['sentAt']).date())}. Confirm to send again.",
                           code="ALREADY_SENT")
        text = (body or "").strip() or p["body"]
        if len(text) > 4096:
            raise bad_request("Message is too long (max 4096 characters)")
        msg = WhatsAppMessage(member_id=member_id, membership_id=p["membershipId"], message_type=p["type"], content=text,
                              to_number=p["to"], provider=self.provider(db).name, status="pending", trigger_source=trigger,
                              sent_by=user.id if user else None)
        try:
            with db.begin_nested():
                db.add(msg)
        except IntegrityError:  # unique (membership, type) for auto reminders
            return {"id": 0, "status": "sent", "error": "duplicate"}
        db.commit()
        r = self._dispatch(db, msg)
        if r["status"] == "failed":
            create_notification(db, type="whatsapp_failed", member_id=member_id, notify_date=today(),
                                title="WhatsApp message failed", message=f"Message to {p['memberName']} failed: {r.get('error')}")
            db.commit()
        return r

    def send_test(self, db, to, body, user):
        num = to_whatsapp_number(to)
        if not num:
            raise bad_request("Enter a valid WhatsApp number")
        text = (body or "").strip() or f"Test message from {get_settings(db)['gym_name']} admin panel."
        msg = WhatsAppMessage(message_type="test", content=text, to_number=num, provider=self.provider(db).name,
                              status="pending", trigger_source="test", sent_by=user.id)
        db.add(msg)
        db.commit()
        return self._dispatch(db, msg)

    def retry(self, db, message_id, user):
        old = db.get(WhatsAppMessage, message_id)
        if not old:
            raise not_found("Message")
        if old.status != "failed":
            raise bad_request("Only failed messages can be retried")
        to = old.to_number
        if old.member_id:
            to, reason = self._eligibility(db, db.get(Member, old.member_id))
            if reason:
                raise bad_request(reason)
        msg = WhatsAppMessage(member_id=old.member_id, membership_id=old.membership_id, message_type=old.message_type,
                              content=old.content, to_number=to, provider=self.provider(db).name, status="pending",
                              trigger_source="retry", retry_of=old.id, sent_by=user.id)
        db.add(msg)
        db.commit()
        return self._dispatch(db, msg)

    def due_members(self, db):
        """Latest membership expiring within the reminder window, or expired
        within the configured look-back window."""
        s = get_settings(db)
        t = today()
        lo, hi = t - timedelta(days=s["whatsapp_due_window_days"]), t + timedelta(days=max(7, s["expiring_soon_days"]))
        members = {m.id: m for m in db.query(Member).filter(Member.status == "active").all()}
        rows = []
        for mid, ms in latest_memberships(db, members.keys()).items():
            if not (lo <= ms.expiry_date <= hi):
                continue
            m = members[mid]
            days = (ms.expiry_date - t).days
            typ = type_for_days(days)
            last = db.query(WhatsAppMessage).filter(WhatsAppMessage.membership_id == ms.id).order_by(WhatsAppMessage.id.desc()).first()
            sent = self._already_sent(db, ms.id, typ)
            to, reason = self._eligibility(db, m)
            rows.append({
                "member_id": mid, "member_code": m.member_code, "full_name": m.full_name, "phone": m.phone,
                "whatsapp_opt_in": m.whatsapp_opt_in, "membership_id": ms.id, "plan_name": ms.plan_name,
                "expiry_date": ms.expiry_date, "days_remaining": days, "suggested_type": typ, "whatsapp_to": to,
                "eligible": reason is None, "ineligible_reason": reason,
                "reminder_status": sent["status"] if sent else ("failed" if last and last.status == "failed" else "pending"),
                "last_message": {"id": last.id, "message_type": last.message_type, "status": last.status,
                                 "sent_at": last.sent_at or last.created_at, "failure_reason": last.failure_reason} if last else None,
            })
        return sorted(rows, key=lambda r: r["expiry_date"])

    def run_automatic_reminders(self, db):
        s = get_settings(db)
        out = {"sent": 0, "failed": 0, "skipped": 0}
        if not s["whatsapp_auto_enabled"]:
            return out
        t = today()
        en = s["whatsapp_auto_types"]
        for d in self.due_members(db):
            days, typ = d["days_remaining"], None
            if days < 0:
                if en.get("after_expiry") and -days >= s["whatsapp_after_expiry_days"]:
                    typ = "after_expiry"
            elif days == 0:
                typ = "expiry_day" if en.get("expiry_day") else None
            else:
                typ = next((k for w, k in ((1, "before_1"), (3, "before_3"), (7, "before_7")) if en.get(k) and days <= w), None)
            if not typ or not d["eligible"]:
                out["skipped"] += 1
                continue
            exists = db.query(WhatsAppMessage.id).filter(
                WhatsAppMessage.membership_id == d["membership_id"], WhatsAppMessage.trigger_source == "auto").filter(
                (WhatsAppMessage.message_type == typ) | (WhatsAppMessage.created_at >= datetime.combine(t, datetime.min.time()))).first()
            if exists:
                out["skipped"] += 1
                continue
            try:
                r = self.send_to_member(db, d["member_id"], typ, trigger="auto", force=True)
                key = "skipped" if r.get("error") == "duplicate" else "failed" if r["status"] == "failed" else "sent"
                out[key] += 1
            except ApiError:
                out["failed"] += 1
        if out["sent"] or out["failed"]:
            audit(db, user=None, action="whatsapp.auto_run", entity_type="whatsapp",
                  description=f"Automatic WhatsApp reminders: {out['sent']} sent, {out['failed']} failed")
            db.commit()
        return out

    def apply_status_update(self, db, provider_message_id, status, error=None):
        """Delivery receipts from provider webhooks. Status only moves forward."""
        m = db.query(WhatsAppMessage).filter(WhatsAppMessage.provider_message_id == provider_message_id).first()
        if not m or status not in RANK:
            return
        if status != "failed" and RANK[status] <= RANK.get(m.status, 0):
            return
        m.status = status
        if error:
            m.failure_reason = error
        ts = now()
        if status == "delivered":
            m.delivered_at = ts
        if status == "read":
            m.read_at = ts
            m.delivered_at = m.delivered_at or ts
        db.commit()


whatsapp_service = WhatsAppNotificationService()
