import os
import random
import threading
import uuid

from ..interface import IWhatsAppProvider, ProviderSendResult


class MockProvider(IWhatsAppProvider):
    """Sandbox for development/demo. Sends nothing; simulates sent -> delivered
    -> read through the same status-update path real webhooks use. Numbers
    ending in 0000 fail, to exercise retry handling."""
    name = "mock"
    label = "Sandbox (no real messages sent)"
    on_status = None  # callable(provider_message_id, status)

    def missing_config(self):
        return []

    def send(self, to, body, reference):
        if to.endswith("0000"):
            return ProviderSendResult(False, error="Recipient is not a valid WhatsApp user (sandbox simulation)")
        mid = f"mock.{uuid.uuid4()}"
        if self.on_status and not os.environ.get("FAKE_TODAY"):
            threading.Timer(3, self.on_status, (mid, "delivered")).start()
            if random.random() < 0.6:
                threading.Timer(9, self.on_status, (mid, "read")).start()
        return ProviderSendResult(True, provider_message_id=mid)
