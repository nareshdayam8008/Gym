"""Contracts for WhatsApp messaging.

All implementations run on the backend only. API credentials come from
environment variables and are never sent to the app. Only official WhatsApp
Business APIs are supported — no WhatsApp Web automation or unofficial APIs.
"""
from abc import ABC, abstractmethod
from dataclasses import dataclass

MESSAGE_TYPES = ("general", "before_7", "before_3", "before_1", "expiry_day", "after_expiry")
DELIVERY_STATUSES = ("pending", "sent", "delivered", "read", "failed")


@dataclass
class ProviderSendResult:
    ok: bool
    provider_message_id: str | None = None
    error: str | None = None


class IWhatsAppProvider(ABC):
    """A WhatsApp Business API provider (Meta Cloud API, Twilio, ...)."""
    name: str
    label: str

    @abstractmethod
    def missing_config(self) -> list[str]:
        """Names of required env vars that are missing (never their values)."""

    @abstractmethod
    def send(self, to: str, body: str, reference: str) -> ProviderSendResult:
        """`to` is E.164 digits without '+', e.g. 919876543210."""


class IWhatsAppNotificationService(ABC):
    @abstractmethod
    def provider_info(self, db) -> dict: ...
    @abstractmethod
    def preview(self, db, member_id: int, type: str | None = None) -> dict: ...
    @abstractmethod
    def send_to_member(self, db, member_id: int, type: str | None = None, body: str | None = None,
                       user=None, force: bool = False, trigger: str = "manual") -> dict: ...
    @abstractmethod
    def send_test(self, db, to: str, body: str, user) -> dict: ...
    @abstractmethod
    def retry(self, db, message_id: int, user) -> dict: ...
    @abstractmethod
    def due_members(self, db) -> list[dict]: ...
    @abstractmethod
    def run_automatic_reminders(self, db) -> dict: ...
    @abstractmethod
    def apply_status_update(self, db, provider_message_id: str, status: str, error: str | None = None): ...
