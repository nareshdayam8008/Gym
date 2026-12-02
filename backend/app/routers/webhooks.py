"""Public endpoints for provider delivery receipts, authenticated by provider
signatures rather than admin login."""
import base64
import hashlib
import hmac

from fastapi import APIRouter, Depends, Request
from fastapi.responses import PlainTextResponse, Response
from sqlalchemy.orm import Session

from ..config import settings
from ..db import get_db
from ..services.whatsapp.service import whatsapp_service

router = APIRouter()


@router.get("/whatsapp/meta")
def meta_verify(request: Request):
    q = request.query_params
    if q.get("hub.mode") == "subscribe" and settings.meta_verify_token and q.get("hub.verify_token") == settings.meta_verify_token:
        return PlainTextResponse(q.get("hub.challenge", ""))
    return Response(status_code=403)


@router.post("/whatsapp/meta")
async def meta_status(request: Request, db: Session = Depends(get_db)):
    raw = await request.body()
    if settings.meta_app_secret:
        expected = "sha256=" + hmac.new(settings.meta_app_secret.encode(), raw, hashlib.sha256).hexdigest()
        if not hmac.compare_digest(request.headers.get("x-hub-signature-256", ""), expected):
            return Response(status_code=401)
    elif settings.production:
        return Response(status_code=503)  # refuse unsigned webhooks in production
    data = await request.json()
    for entry in data.get("entry", []):
        for ch in entry.get("changes", []):
            for st in (ch.get("value") or {}).get("statuses", []):
                if st.get("status") in ("sent", "delivered", "read", "failed"):
                    err = (st.get("errors") or [{}])[0]
                    whatsapp_service.apply_status_update(db, st["id"], st["status"], err.get("title") or err.get("message"))
    return Response(status_code=200)


@router.post("/whatsapp/twilio")
async def twilio_status(request: Request, db: Session = Depends(get_db)):
    if not settings.twilio_token:
        return Response(status_code=503)
    form = dict(await request.form())
    url = settings.public_base_url + request.url.path
    data = url + "".join(k + str(form[k]) for k in sorted(form))
    expected = base64.b64encode(hmac.new(settings.twilio_token.encode(), data.encode(), hashlib.sha1).digest()).decode()
    if not hmac.compare_digest(request.headers.get("x-twilio-signature", ""), expected):
        return Response(status_code=401)
    mp = {"queued": "pending", "sent": "sent", "delivered": "delivered", "read": "read", "failed": "failed", "undelivered": "failed"}
    if form.get("MessageSid") and form.get("MessageStatus") in mp:
        whatsapp_service.apply_status_update(db, form["MessageSid"], mp[form["MessageStatus"]],
                                             f"Twilio error {form['ErrorCode']}" if form.get("ErrorCode") else None)
    return Response(status_code=204)
