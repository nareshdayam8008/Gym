import httpx

from ....config import settings
from ..interface import IWhatsAppProvider, ProviderSendResult


class TwilioProvider(IWhatsAppProvider):
    """Twilio Programmable Messaging for WhatsApp."""
    name = "twilio"
    label = "Twilio WhatsApp"

    def missing_config(self):
        return [k for k, v in (("TWILIO_ACCOUNT_SID", settings.twilio_sid), ("TWILIO_AUTH_TOKEN", settings.twilio_token),
                               ("TWILIO_WHATSAPP_FROM", settings.twilio_from)) if not v]

    def send(self, to, body, reference):
        frm = settings.twilio_from if settings.twilio_from.startswith("whatsapp:") else f"whatsapp:{settings.twilio_from}"
        form = {"From": frm, "To": f"whatsapp:+{to}", "Body": body}
        if settings.public_base_url:
            form["StatusCallback"] = f"{settings.public_base_url}/api/webhooks/whatsapp/twilio"
        try:
            r = httpx.post(f"https://api.twilio.com/2010-04-01/Accounts/{settings.twilio_sid}/Messages.json",
                           auth=(settings.twilio_sid, settings.twilio_token), data=form, timeout=15)
            data = r.json() if r.content else {}
            if r.status_code >= 400:
                return ProviderSendResult(False, error=data.get("message") or f"HTTP {r.status_code}")
            return ProviderSendResult(True, provider_message_id=data.get("sid"))
        except httpx.HTTPError as e:
            return ProviderSendResult(False, error=f"Network error: {e}")
