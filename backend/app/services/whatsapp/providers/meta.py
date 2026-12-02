import httpx

from ....config import settings
from ..interface import IWhatsAppProvider, ProviderSendResult


class MetaCloudProvider(IWhatsAppProvider):
    """Meta WhatsApp Business Cloud API."""
    name = "meta"
    label = "Meta WhatsApp Business Cloud API"

    def missing_config(self):
        out = []
        if not settings.meta_token:
            out.append("META_WA_ACCESS_TOKEN")
        if not settings.meta_phone_id:
            out.append("META_WA_PHONE_NUMBER_ID")
        return out

    def send(self, to, body, reference):
        # Business-initiated messages outside the 24h window need an approved
        # template; if configured, the personalised text is its body parameter.
        if settings.meta_template:
            payload = {"messaging_product": "whatsapp", "to": to, "type": "template", "template": {
                "name": settings.meta_template, "language": {"code": settings.meta_template_lang},
                "components": [{"type": "body", "parameters": [{"type": "text", "text": body}]}]}}
        else:
            payload = {"messaging_product": "whatsapp", "to": to, "type": "text", "text": {"preview_url": False, "body": body}}
        try:
            r = httpx.post(f"https://graph.facebook.com/{settings.meta_api_version}/{settings.meta_phone_id}/messages",
                           headers={"Authorization": f"Bearer {settings.meta_token}"}, json=payload, timeout=15)
            data = r.json() if r.content else {}
            if r.status_code >= 400:
                return ProviderSendResult(False, error=(data.get("error") or {}).get("message") or f"HTTP {r.status_code}")
            return ProviderSendResult(True, provider_message_id=(data.get("messages") or [{}])[0].get("id"))
        except httpx.HTTPError as e:
            return ProviderSendResult(False, error=f"Network error: {e}")
