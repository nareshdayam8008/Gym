# Gym Admin

A gym management admin app for members, plans, payments, expiry tracking, notifications and WhatsApp renewal reminders.

| Part | Tech | Folder |
|---|---|---|
| App (web, Android, iOS from one codebase) | Flutter 3.50 / Dart 3.14 | `app/` |
| API, business rules, scheduler, WhatsApp | FastAPI, SQLAlchemy 2, SQLite (PostgreSQL-ready) | `backend/` |

The phone apps and the web app talk to the same FastAPI server. In production, the backend also serves the Flutter web build, so the web app and API share one address.

## Run the backend

```bash
cd backend
python3 -m venv .venv && .venv/bin/pip install -r requirements.txt
cp .env.example .env      # then edit
.venv/bin/uvicorn app.main:app --host 0.0.0.0 --port 8000
```

- **First start:** an empty database gets a Super Admin from `ADMIN_EMAIL` / `ADMIN_PASSWORD`. With `SEED_DEMO=true`, demo data is loaded too.
- **Demo logins:** `admin@gym.local` / `Admin@123`, `manager@gym.local` / `Manager@123` (Admin), `staff@gym.local` / `Staff@123` (Staff).
- **Interactive API docs:** http://localhost:8000/docs
- **Tests:** `.venv/bin/pytest -q`

## Build the app

Install Flutter (stable), then:

```bash
cd app
flutter pub get
flutter build web --release --no-web-resources-cdn     # served by the backend at /
flutter build apk --release                            # Android  -> build/app/outputs/flutter-apk/app-release.apk
flutter build appbundle --release                      # Android for Play Store
flutter build ipa --release                            # iOS (needs a Mac with Xcode + Apple developer account)
```

- **Server address on mobile:** on first launch, the Android/iOS app asks for the server address, e.g. `https://gym.example.com`. To bake it in instead, add `--dart-define=API_BASE_URL=https://gym.example.com` to the build command.
- **Use HTTPS in production.** Plain `http://` is allowed only for local and LAN testing.
- **Development:** `flutter run -d chrome --dart-define=API_BASE_URL=http://localhost:8000`, or `flutter run` with a device or emulator attached.
- **Signing:** release builds for the stores need your own signing keys. See Flutter's Android and iOS deployment guides.

## Design notes

**Database tables** (`backend/app/models.py`): `users`, `members`, `gym_plans`, `memberships`, `payments`, `notifications`, `whatsapp_templates`, `whatsapp_messages`, `settings`, `audit_logs`.

**Relationships:** Member → Memberships → GymPlan, Membership → Payments, Member → Payments and Member → Notifications/WhatsApp messages.

**Derived, not stored:** membership state (active / expiring / expired / upcoming), days remaining, the member's "Expired" status, pending amounts and current membership. These are computed in `services/membership.py`.

**Business rules:**
- **Renewals and history:** a renewal always inserts a new membership. Old memberships and payments are never overwritten or deleted. Cancelling marks a record as cancelled and keeps it.
- **Price snapshots:** plan name, duration and price are copied onto each membership and payment, so later plan edits don't change history.
- **Expiry dates:** expiry = start + duration − 1 day (10-Dec-2026 + 3 months → 09-Mar-2027). Admins can override it, and the override is audited with a reason.
- **No duplicate notifications:** partial unique indexes on (membership, type) for notifications and for automatic WhatsApp reminders. Manual re-sends ask for confirmation.
- **Current membership:** only one is shown as current, the one in force today, otherwise the next upcoming one, otherwise the latest.
- **Audit log:** every important change is recorded with the user, the member, and old/new values.

**Roles:**
- **Super Admin:** everything, including admin users.
- **Admin:** members, plans, payments, reports, WhatsApp templates and settings, and the audit log.
- **Staff:** members, memberships, payments and manual WhatsApp sends. Staff cannot edit plans, see reports, change settings or issue refunds.

## WhatsApp

- **Code layout:** `IWhatsAppNotificationService` (interface) and `WhatsAppNotificationService` (implementation) are in `backend/app/services/whatsapp/`. Providers implement `IWhatsAppProvider`: `MetaCloudProvider`, `TwilioProvider`, and `MockProvider` (a sandbox that sends nothing and simulates delivered/read; numbers ending in `0000` fail).
- **Credentials:** these are read only from server environment variables. The app only ever sees which variable *names* are missing. All sending happens on the backend, through official Business APIs only.
- **Checks before sending:** the number must be valid, the member must have opted in (configurable) and the member must be active.
- **Delivery receipts:** these arrive at `/api/webhooks/whatsapp/meta` (verify token + `X-Hub-Signature-256`) and `/api/webhooks/whatsapp/twilio` (`X-Twilio-Signature`).
- **Meta templates:** Meta requires an approved template for business-initiated messages. Set `META_WA_TEMPLATE_NAME` to a template with one body parameter.
- **Automatic reminders:** these run hourly when enabled in Settings → WhatsApp.

## Note on Flutter 3.50

Flutter 3.50 is moving Material widgets into a separate `material_ui` package. Third-party packages such as fl_chart still use `package:flutter/material.dart`, so the app does too, with the deprecation lint silenced in `analysis_options.yaml`. Migrate once the dependencies do.
