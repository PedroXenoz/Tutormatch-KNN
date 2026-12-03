# Archived: TutorMatch System Summary and Next Steps

This is a historical status snapshot. Its folder paths and runtime notes may
be outdated; use the root README and `docs/setup/` for the current system.

**Updated:** 30 November 2026

**Purpose:** Review the current system functionality, verify the core flows, and decide which features to add next.

## 1. System overview

| Component | Current implementation |
|---|---|
| Mobile and web client | Flutter app in `app/` |
| API | Python Flask in `backend_flask/` |
| Database | PostgreSQL, using the existing schema and migrations in `backend/migrations/` |
| Original backend | Dart Frog in `backend/`; retained as a reference, not the API used by the app |
| Old Flask source and design references | Kept in `reference/` |

The Flutter app communicates with the Flask API over HTTP. It does not connect to PostgreSQL directly and contains no database credentials. The Android emulator reaches the API at `http://10.0.2.2:8080`; Flutter Web uses `http://localhost:8080`.

### Current local run status

As of this update, PostgreSQL is running, the Flask API returned `200 {"ok":true}` from `/health`, and the Flutter app built and launched on the Android emulator. Local email is still in development mode, so OTPs are not sent to real Gmail inboxes.

## 2. Features currently implemented

### Landing page and app navigation

- Flutter landing page with looping hero background video, sticky navigation, smooth in-page section scrolling, and a first-visit splash video.
- The splash video is shown once per browser profile and site origin; its playback is stored in browser local storage, so new tabs and reloads skip it. Clearing that site's browser data allows it to play again. The separate “Watch How It Works” video remains available.
- Landing sections fade and slide into view as they are reached; feature and process cards animate on hover. Mouse-wheel scrolling on the landing page glides between positions while preserving touch scrolling.
- Home, login, and registration routes use subtle transitions. Registration steps animate as users move between sections.
- Login, registration password and confirmation fields, and password reset support animated show/hide controls. Password fields remain hidden by default.
- Auth back buttons use a consistent styled control; registration sections have distinct icons and animated transitions.
- Login and registration entry points.
- Signed-in app navigation for Search, Requests, Chats, Notifications, and Profile.
- Android emulator and Flutter Web targets are available.

### Accounts and authentication

- Student or tutor account registration, email verification, login, and logout.
- Six-digit email OTPs, resend throttling, expiry, attempt limits, and HMAC-protected storage.
- Bearer JWT access tokens and rotating refresh tokens; refresh-token reuse revokes the token family.
- Tiered login lockouts and IP/account rate limits.
- Password recovery using the reset flow and security questions.
- Passwords are hashed; security answers are normalized and hashed.
- Registration allows student and tutor roles; admin accounts are not created through public signup.

### Onboarding and profiles

- Profile onboarding and editing for personal and education details, bio, location, subjects, availability, learning style, and learning goals.
- Tutor hourly rate and student budget fields.
- Profile photo upload.
- Profile completeness checks.
- Public profile pages and privacy controls for phone and address information.
- Subject and education-level reference data from the API.

### Search and matching

- Students can search for tutors; tutors can search for students.
- Search is explicit: results are not requested until the user presses Search.
- Filters include relevant subjects, level, format, schedule, budget/rate, distance, and profile attributes.
- Weighted ranking considers subject/level, availability, budget/rate, distance, style/goal overlap, and profile completeness.
- When few candidates match, distance may be relaxed and the UI shows which filter was relaxed.
- Search and public profiles apply privacy and block rules.
- The evaluation write-up reports results against subject-only, popularity, and random baselines; it cautions that the demo dataset is small. See [evaluation results](./backend_flask/docs/04-evaluation.md).

### Requests and conversations

- Students can send tutoring requests to tutors; the app shows incoming and outgoing requests.
- Requests can be accepted, declined, or cancelled. Accepting opens a private conversation.
- Pending requests expire; request and message rate limits are enforced by the API.
- Chat supports text messages, unread counts, and read markers.
- While a chat is open and the app is in the foreground, it polls for updates every five seconds.
- Session proposals and their actions are available inside a conversation.

### Tutoring sessions

- Propose a session with its time, duration, format, and optional details.
- Participants can accept, decline, reschedule, cancel, or complete sessions subject to state and role rules.
- Session changes create system messages and in-app notifications.

### Notifications

- In-app notifications for request, message, and session events.
- Unread counts, mark-one-read, and mark-all-read.
- Notifications are persisted in PostgreSQL; there is no mobile push-notification service.

### Safety and privacy

- Report another user with a supported reason and optional details.
- Block and unblock users; view the current user's blocked list.
- Blocking hides users from each other's search, locks shared conversations, and cancels pending requests.
- Report-and-block can apply its related actions atomically.
- Public profiles omit private account data; chat and safety records are restricted to their participants/owners.
- Analytics payloads are sanitized to remove sensitive data.

### Analytics

- The API accepts a limited set of non-sensitive product events.
- An admin-only API endpoint returns aggregate system metrics.
- There is no dedicated analytics or moderation dashboard in the Flutter app.

## 3. Important rules and limits

- OTPs expire after five minutes, allow at most five attempts, and resend is throttled.
- Login lockout tiers are 3, 6, 9, and 12 failures, with 15 seconds, 30 seconds, 60 seconds, and 15 minutes of lockout.
- The normal access token lasts 15 minutes; refresh tokens last 30 days and rotate on use.
- Requests are student-to-tutor, limited to five per day, and expire after seven days.
- Only one pending request per user pair is allowed.
- Chat is available after a request is accepted; messages are rate-limited.
- Search locations use coarse/rounded distance; exact coordinates are not exposed.
- Blocking pauses most actions between the pair; decline/cancel behavior follows the documented API rules.

For endpoint shapes, validation rules, privacy requirements, and error responses, see the [Flask API contract](./backend_flask/docs/02-api-contract.md) and [data model](./backend_flask/docs/03-data-model.md).

## 4. Current limitations and not-yet-built features

- **Real email delivery is not configured.** `MAIL_DEV_MODE=true` writes OTP/reset messages to `backend_flask/outbox.log` and the API log. To send real email, configure SMTP locally in `backend_flask/.env`; for Gmail, use a Google App Password, not the regular account password.
- **Live refresh is limited.** An open chat polls every five seconds. Requests, conversation lists, and notifications do not have system-wide real-time updates or push delivery.
- **No saved profiles, reviews, or tutor verification workflow** in the current app/API.
- **No chat attachments, voice/video calls, or account-deletion flow.**
- **No admin dashboard.** Aggregate analytics are API-only and admin-restricted.
- **Flutter UI test coverage is limited.** A focused widget test covers smooth mouse-wheel scrolling; end-to-end student/tutor journey tests are not yet present. Backend pytest coverage exists for authentication, database behavior, profiles/search, interactions, and hosting.
- **Login reCAPTCHA v2 is integrated for Flutter Web and Android.** When both keys are configured, the login screen loads Google's checkbox challenge and requires a valid token before submitting; Flask verifies the token before looking up the account. The current local setup has no keys configured, so the app labels verification as disabled and continues to rely on server-side lockouts and rate limits. To enable it, set `RECAPTCHA_SITE_KEY` and `RECAPTCHA_SECRET_KEY` in `backend_flask\.env`; configure the site key for `localhost` and never put the secret in Flutter or source control. See the [Flask run guide](./backend_flask/README.md).
- The current setup is for local development; public deployment, HTTPS, and production email configuration still need separate work.

## 5. Demo data and practical review

The Flask seeder creates fictional `@example.test` users and uses the demo password `demo1234`. Example accounts include `ana@example.test` (student) and `maria@example.test` (tutor). The seed/reset command only targets demo-domain accounts:

```powershell
Set-Location C:\Users\pedro\Documents\tutormatch_ai\backend_flask
.\.venv\Scripts\python.exe seed_demo.py --reset
```

`--reset` replaces the seeded demo accounts and their related data; do not use it if you need to preserve current demo interactions.

### Core-flow review checklist

- [ ] Register one student and one tutor; verify OTP using the development outbox.
- [ ] Confirm the landing splash video plays on first visit, then is skipped in a new tab or after reload; clear site data to replay it.
- [ ] Review mouse-wheel scrolling and the landing, login, and registration transitions on desktop and mobile.
- [ ] Complete onboarding for both roles and edit profile details/photo.
- [ ] Search from both roles, inspect filters/ranking, and open a public profile.
- [ ] Send a request, accept it from the other account, then confirm the conversation opens.
- [ ] Exchange messages between accounts and confirm the receiving chat updates without a manual refresh.
- [ ] Propose a session and exercise accept, decline, reschedule, cancel, and completion rules.
- [ ] Read notifications and test mark-one-read / mark-all-read.
- [ ] Test report, block, blocked-list, and unblock behavior.
- [ ] Confirm private contact information is not shown to an unrelated account.
- [ ] Confirm a non-admin account cannot access the analytics summary.

## 6. Run the system locally

The full setup guide is in the repository [README](./README.md). Current local services can be run in separate VS Code terminals:

### PostgreSQL

Start the local PostgreSQL service and ensure the `tutormatch` database, app role, and existing migrations are set up. See the [PostgreSQL guide](./backend/README.md). Do not start the Dart Frog backend; it is retained as a reference.

### Flask API

The local `.venv` and ignored `.env` are already set up on this workstation. From a new terminal:

```powershell
Set-Location C:\Users\pedro\Documents\tutormatch_ai\backend_flask
.\.venv\Scripts\python.exe app.py
```

Check database/API readiness from another terminal:

```powershell
curl.exe http://127.0.0.1:8080/health
```

### Flutter app

With an Android emulator already running:

```powershell
Set-Location C:\Users\pedro\Documents\tutormatch_ai\app
flutter run -d emulator-5554
```

Use the device ID reported by `flutter devices` if it differs. For Chrome, the documented command is `flutter run -d chrome --web-port 80`; port 80 keeps the origin at `http://localhost`, which is allowed by the local API CORS configuration.

### Backend tests

From `backend_flask`, run tests against the separate `tutormatch_test` database:

```powershell
.\.venv\Scripts\python.exe -m pytest tests
```

Do not put `.env` values in this document, screenshots, chat, or Git.

## 7. Suggested next steps

1. **Review and verify the core flows** using the checklist above; note which behaviors feel incomplete or confusing.
2. **Choose the real-time scope.** Decide whether requests, unread badges, and notifications should poll periodically, use push notifications, or use a WebSocket/event stream. The current five-second chat polling can remain until a broader design is chosen.
3. **Choose whether real email is needed now.** If yes, configure and test SMTP locally without sharing credentials. Otherwise, keep the development outbox for testing.
4. **Prioritize additional product features** only after reviewing the core flows. Candidates: saved tutors, reviews, tutor verification, attachments, calls, account deletion, and an admin moderation/analytics interface.
5. **Add Flutter integration tests** for the most important student/tutor journeys before broad UI changes.
6. **Plan production readiness separately:** HTTPS, deployment configuration, email delivery, database backups, and removal/rotation of demo credentials.

## 8. Project references and safety notes

- [Full-system run guide](./README.md)
- [Flask API guide](./backend_flask/README.md)
- [Flask API contract](./backend_flask/docs/02-api-contract.md)
- [Data model](./backend_flask/docs/03-data-model.md)
- [Evaluation](./backend_flask/docs/04-evaluation.md)
- [Migration plan and design decisions](./MIGRATION_PLAN.md)

The existing `backend/` Dart implementation, migrations, and `reference/` materials are retained for reference. Keep local `.env` files private and never change the authoritative PostgreSQL schema without an approved migration plan.
