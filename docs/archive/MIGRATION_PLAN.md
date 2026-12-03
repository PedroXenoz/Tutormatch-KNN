# Archived: TutorMatch Dart/Flutter + PostgreSQL Migration Plan

This is a historical project plan. Its paths and architecture notes describe
an earlier repository layout; use the root README and `docs/setup/` for the
current system.

**Status:** Step 1 plan only. No application code, database setup, or scaffolding is authorized before approval.

## Scope and evidence

The target is the Android-only Flutter app, Dart Frog API, PostgreSQL 16 database, and shared Dart DTO package. The immutable source is `reference/TutorMatch_Referrence-master`; it is for comparison only and must not be edited or copied into runtime code. The release/build scope will exclude that reference subtree so the shipped product contains no legacy Python, MySQL, JavaScript, HTML, or Tailwind implementation.

The primary specifications reviewed were all four files under `docs/`, followed by `schema.sql`, all 62 Flask route declarations and the relevant `app.py` handlers in sections, `security.py`, `db.py`, `mailer.py`, `evaluation.py`, `seed_demo.py`, seed/evaluation fixtures, and the HTML/JS/CSS screen and design sources.

### Source/spec discrepancies to resolve deliberately

| Topic | What the source implements | What the docs/request say | Plan treatment |
|---|---|---|---|
| Password hashing | Werkzeug default scrypt hash (and scrypt for recovery answers). | API docs mention bcrypt. | Recommend preserving scrypt behavior with a vetted Dart implementation; approval requested below. There are no existing production hashes to migrate in this new database. |
| Registration confirmation | A mismatching confirmation is rejected only when the confirmation field is non-empty. | Docs require confirmation. | Enforce a required confirmation matching the password; this follows the documented rule and closes the source validation gap. |
| CAPTCHA | reCAPTCHA v2 is checked only when a secret key is configured; otherwise it is skipped. | User explicitly says not to implement the mobile replacement before approval. | No mobile CAPTCHA implementation in the plan's build until approved. Recommendation and tradeoff are in Open questions. |
| Search filters | The server does not reject an empty criteria set. When fewer than three candidates remain, it can relax distance and reports `relaxedFilters`; style/goal are score inputs, not hard filters. | Docs require a criterion and say not to relax automatically; the mobile plan calls for a relaxed-filter state. | Require at least one criterion and explicit submit. Whether distance auto-relaxation is retained or becomes user-confirmed remains an open decision. |
| Password reset | Implemented in Flask, including hashed reset tokens and recovery answers. | Some docs label reset and related tables V1.5. | Include it in Phase 2 as explicitly requested. |
| V1.5 features | `reviews`, `saved_profiles`, and `verification_requests` are described in the data-model doc, but absent from the SQL schema and current API routes. | Screen/design references include saved-profile/review concepts. | Exclude until approved; do not invent endpoints or tables silently. |
| Public IDs | SQL and Flask responses primarily use numeric IDs; the API spec includes opaque/prefixed example IDs. | Shared DTO/API representation is not resolved. | Keep BIGINT identity keys in PostgreSQL; settle the external JSON ID representation before DTO contracts are frozen. |
| Blocking and sessions | Blocking hides profiles, cancels pending requests, locks shared conversations, and pauses most session actions. Source still permits decline/cancel actions while blocked. | Business-rule summary says blocks pause session actions. | Preserve source exceptions unless the user chooses the stricter documented rule. |
| Account/settings | The UI describes account/settings actions, but there is no account-deletion API route. | No deletion behavior or retention policy is specified. | No deletion endpoint in the initial migration unless specified. |

## 1. Endpoint inventory

Authentication below describes the source behavior; the target uses Bearer access tokens instead of browser cookies. “Public” means no signed-in identity is needed. Successful API responses retain the source's response intent; JWT fields and the refresh endpoint are target additions. Error responses should follow the shared API error envelope and preserve source status/error semantics unless a discrepancy is explicitly approved.

### API routes (47 source routes + 1 target addition)

| Method and path | Auth | Request → response shape | Principal rules |
|---|---|---|---|
| `GET /api/csrf` | Public (legacy web) | No body → CSRF token object. | Cookie/CSRF support is unnecessary for Bearer-token mobile calls; no mobile equivalent planned. |
| `GET /api/health` | Public | No body → health/DB status; failure is non-2xx. | Target health check will probe PostgreSQL; Phase 0 can report service health without requiring a configured database. |
| `GET /api/public-config.js` | Public (legacy web) | JavaScript config containing public CAPTCHA site key. | Remove from mobile API; app config is supplied by `--dart-define`. |
| `GET /api/auth/me` | Optional session | No body → current user and `onboardingRequired`, or unauthenticated response. | Target requires/validates access token for a current-user response. |
| `GET /api/session/ping` | Signed in | No body → session/ping status. | Browser idle-session behavior is replaced by JWT expiry/refresh. |
| `POST /api/auth/register` | Public | Account, fixed role, profile/about fields, password confirmation, availability and three recovery Q/A pairs → created user, verification-required/email status. | Single transaction for user/profile/availability/questions; password/recovery validation; OTP sent after commit. |
| `POST /api/auth/login` | Public | Email, password, optional remember/CAPTCHA fields → user and onboarding status; target also returns access/refresh tokens. | Verified email required. Apply exact lockout tiers, IP rate limit, and security-event logging. |
| `POST /api/auth/verify-email` | Public | Email + six-digit OTP → verified user/onboarding status; target returns tokens if sign-in follows verification. | HMAC-SHA256 OTP, 5-minute expiry, maximum five attempts. |
| `POST /api/auth/resend-otp` | Public | Email → generic accepted response. | Same generic response for existing/non-existing accounts except explicit rate-limit errors; account and IP throttles apply. |
| `POST /api/auth/forgot-password` | Public | Email → generic accepted response. | Do not reveal account existence; dev mode emits reset link to console and `outbox.log`. |
| `POST /api/auth/reset-password` | Public | Reset token, new password, recovery answers → success/message. | Token is stored hashed and expires in 30 minutes; require valid hashed/normalized recovery answers where present; limit failed answers. |
| `GET /api/auth/security-questions` | Public | No body → security-question key/text list. | Used to render recovery setup. |
| `GET /api/auth/reset-context` | Public | Reset token (query) → valid token context and required question prompts. | No answer/hash disclosure; reject expired/consumed tokens. |
| `POST /api/auth/logout` | Signed in | No body → success. | Target revokes the active refresh token/family; access token expires naturally or is invalidated via session version. |
| `POST /api/auth/refresh` *(target addition)* | Refresh token | Refresh token → new access/refresh token pair. | Not present in Flask; required for rotating JWT sessions. Rotate transactionally and reject/revoke reuse. |
| `GET /api/subjects` | Public | Optional query → subject list. | Seed canonical subjects from source; search/filter as source does. |
| `GET /api/levels` | Public | No body → supported student/tutor level options. | Preserve source values and labels. |
| `GET /api/me/profile` | Signed in | No body → private owner profile. | Includes fields the owner may see; do not return exact coordinates publicly. |
| `GET /api/me/security-questions` | Signed in | No body → current question identifiers/prompts, never answers. | Answers remain one-way hashed. |
| `PUT /api/me/security-questions` | Signed in | Three replacement Q/A pairs → success. | Validate distinct questions and store hashes in one transaction. |
| `GET /api/me/completeness` | Signed in | No body → percent, required completion state, missing fields. | Used by onboarding and dashboard prompts. |
| `PATCH /api/me/profile` | Signed in | Partial profile/about/subjects/availability payload → updated profile. | Validate allowed fields, role-specific values, and related writes transactionally. |
| `POST /api/me/photo` | Signed in | Multipart avatar → photo URL/result. | Source limit is 1 MiB; validate image content/type, use generated filename, and serve by URL. |
| `GET /api/search/tutors` | Signed-in student | Search criteria, page/limit → paginated matches with score, band, reasons, overlap, warnings, breakdown. | Explicit search only; hard filters, weighted scoring and privacy rules apply. |
| `GET /api/search/students` | Signed-in tutor | Search criteria, page/limit → same match/result shape. | Same scoring/filter rules, opposite-role restriction. |
| `GET /api/profiles/{profile_id}` | Signed in | No body → privacy-safe public profile preview. | Only public/coarse fields; contact/private fields restricted to owner or eligible accepted match. |
| `POST /api/requests` | Signed in | Target user/profile, optional subject/message/slot/format → created request. | Opposite roles; both profiles must meet source requirements; five/day; seven-day expiry; one pending pair in either direction; blocks prevent request. |
| `GET /api/requests` | Signed in | Direction/status/page/limit → request list and pagination/counts. | Incoming/outgoing visibility is participant-scoped. |
| `PATCH /api/requests/{request_id}` | Signed in | Action (`accept`, `decline`, `cancel`) → updated request and, on accept, conversation ID. | Only the appropriate participant may act. Acceptance atomically creates conversation and initial system message. |
| `GET /api/conversations` | Signed in | Optional page/limit (docs also describe a tab) → participant conversation summaries and unread counts. | Source does not implement the documented `tab` filter; visibility and blocked/locked treatment need consistent target behavior. |
| `GET /api/conversations/{conversation_id}` | Signed in | No body → conversation detail/participant state. | Participant-only. Source creates no conversation row until a request is accepted. |
| `GET /api/conversations/{conversation_id}/messages` | Signed in | Optional before/limit → message page and pagination indicator. | Participant-only; bounded pagination; text and system messages. |
| `POST /api/conversations/{conversation_id}/messages` | Signed in | Text message → created message. | Maximum 2,000 characters, 30/minute; reject blocked/locked chat; create notification as applicable. |
| `PATCH /api/conversations/{conversation_id}/read` | Signed in | Optional last-message marker → success. | Participant-only read marker; update unread state consistently. |
| `GET /api/notifications` | Signed in | Optional page/limit/unread filter → list, unread count, pagination. | User-scoped; persist notification records. |
| `PATCH /api/notifications/{notification_id}/read` | Signed in | No body → success. | Only owner can mark read. |
| `PATCH /api/notifications/read-all` | Signed in | No body → success/count. | Marks only the signed-in user's notifications. |
| `POST /api/sessions` | Signed in | Conversation, proposed time/duration/details → proposal. | Conversation participants only; role/action rules and blocking apply. |
| `GET /api/sessions` | Signed in | Optional status/conversation/page → session proposals. | Return only participant-visible proposals. |
| `PATCH /api/sessions/{session_id}` | Signed in | Action (`accept`, `decline`, `reschedule`, `cancel`, `complete`) and action-specific fields → updated proposal. | Validate actor role and state transition; preserve source's blocked decline/cancel exceptions unless changed. |
| `POST /api/reports` | Signed in | Target/reason/details and optional conversation context → report result. | Validate reason/text and prevent invalid self-report; report-and-block composition is an open choice. |
| `POST /api/conversations/{conversation_id}/report` | Signed in | Reason/details → report result. | Must be a conversation participant; same report constraints. |
| `POST /api/blocks/{user_id}` | Signed in | No body → block result. | Hides pair both ways, cancels pending requests, locks shared chats and pauses session actions per source. |
| `POST /api/conversations/{conversation_id}/block` | Signed in | No body → block the other participant/result. | Participant-only; apply the same block effects. |
| `DELETE /api/blocks/{user_id}` | Signed in | No body → success. | Only the blocker may remove their block. |
| `GET /api/blocks` | Signed in | No body → current user's blocked-user list. | Do not expose another user's block list. |
| `POST /api/events` | Signed in | Event name + bounded JSON payload → accepted result. | Persist analytics event; validate/limit payload and avoid sensitive data. |
| `GET /api/analytics/summary` | Admin | Optional date/range filters → aggregate counts/summary. | Admin-only; no user-level private data in aggregates. |

### Legacy page/static routes (15)

These are source routes, not target mobile endpoints. Their functional destinations are mapped below; raw HTML/JS/CSS pages will not ship.

| Source route(s) | Auth | Target disposition |
|---|---|---|
| `GET /`, `/index.html` | Public | Guest landing/auth entry in Flutter. |
| `GET /signup`, `/signup.html` | Public | Flutter three-step signup and OTP flow. |
| `GET /signup.css`, `/styles.css`, `/dashboard.css`, `/onboarding.css` | Public/static | Translate tokens and layout behavior into `ThemeData` and reusable widgets. |
| `GET /script.js` | Public/static | Flutter landing/auth controller and route behavior. |
| `GET /dashboard.html` | Signed in | Flutter authenticated app shell; route guard replaces page gate. |
| `GET /onboarding`, `/onboarding.html` | Signed in | Flutter onboarding wizard. |
| `GET /js/{path}` | Public/static | Port module behavior to typed Dart features/providers; do not serve JS. |
| `GET /videos/{path}` | Public/static | Ignore reference videos as requested. |
| `GET /uploads/{path}` | Public/static | Replace with safe backend avatar URL serving; never expose filesystem paths. |

## 2. Database/table inventory and PostgreSQL translation

The implemented MySQL schema contains 17 tables. The documented V1.5 tables are not part of that schema. The PostgreSQL design will preserve implemented fields, constraints, relationships, and indexes, while adding a refresh-token store for the required rotating JWT flow and a migration ledger managed by the runner.

| Source table | Purpose and PostgreSQL plan |
|---|---|
| `users` | Identity `BIGINT` key; normalized unique email; role/status checks; password hash, verification, login failures/lockout, session version, and audit timestamps. Keep `admin` internal-only if needed for analytics; public registration allows only student/tutor. |
| `email_otps` | HMAC digest, expiry, attempt count, sent/consumed timestamps and user/IP linkage; never store the raw OTP. |
| `password_resets` | Hashed reset token, expiry/consumption and attempt tracking; never store raw reset token. |
| `user_security_questions` | User/question reference and password-hash answer; enforce distinct question keys per user. |
| `security_events` | Event type, user/IP/context and UTC timestamp for login/security auditing. |
| `profiles` | User profile, role-specific/about fields, location/coarse geohash, rate/format, completion state, avatar URL, and JSON tag fields. Preserve owner/private versus public fields. |
| `subjects` | Canonical subject seed data and display metadata; preserve source keys/uniqueness. |
| `profile_subjects` | Profile-to-subject association, level/rate details and unique pair constraints. |
| `availability_slots` | Profile weekday/time ranges and timezone semantics; retain range validation and profile FK. |
| `match_requests` | Requester/recipient, optional subject/message/slot, state, expiry/action timestamps; enforce valid status and pending-pair constraints. |
| `conversations` | Accepted request pair/conversation state and participant linkage; unique relation to accepted request. |
| `messages` | Text/system message, sender, timestamp, read markers; conversation FK and bounded content validation. |
| `session_proposals` | Proposed schedule, proposer, status and lifecycle timestamps/details; CHECK valid statuses and FKs. |
| `reports` | Reporter/target, optional conversation, reason/details/status and timestamps. |
| `blocks` | Blocker/blocked pair and creation time; unique ordered pair, not symmetric duplicate rows. |
| `analytics_events` | User, event name, `jsonb` payload and timestamp; bounded payload size. |
| `notifications` | User, type/reference/payload, read and creation timestamps; indexed for unread/list queries. |
| **Target addition: `refresh_tokens`** | Store only a token digest/JTI, user, family, expiry, rotation/revocation/replacement metadata. Rotation and reuse detection are transactional; raw refresh credentials exist only on client/server request boundaries. |
| **Runner addition: `schema_migrations`** | Applied migration version, name/checksum and applied timestamp; created/managed by the Dart runner. |
| Documented only: `reviews`, `saved_profiles`, `verification_requests` | Not in source schema or current Flask routes. V1.5 candidates only; exclude pending scope decision. |

**Translation rules:** MySQL `AUTO_INCREMENT` becomes `GENERATED ALWAYS AS IDENTITY` for integer IDs; `UNSIGNED` becomes a nonnegative `CHECK`; `ENUM` becomes `TEXT` plus a named `CHECK` (unless a strong need for PostgreSQL enum types emerges); UTC `DATETIME` becomes `TIMESTAMPTZ`; date/time-of-day fields remain `DATE`/`TIME` with explicit timezone interpretation; `TINYINT(1)` becomes `BOOLEAN` and numeric tinyints become checked small integers; `JSON` becomes `JSONB`. Preserve foreign keys, uniqueness, delete behavior, and query indexes. Replace `ON DUPLICATE KEY UPDATE` with `ON CONFLICT ... DO UPDATE` and `INSERT IGNORE` with `ON CONFLICT ... DO NOTHING`. PostgreSQL `postgres` package placeholders are positional (`$1`, `$2`, ...). SQL text remains static and all values parameterized; any dynamic sort/filter fragments must come from a fixed whitelist.

Use explicit transactions where the source does: signup writes; multi-part profile/subject/availability updates; request acceptance plus conversation/system message/notifications; message plus notification/read state; session transitions; block side effects; question replacement; and refresh-token rotation. Use UTC timestamps at the DB boundary and serialize ISO-8601 timestamps.

## 3. Screen and module mapping

Flutter organization: `/app/lib/features/<feature>/{data,domain,presentation}`; Riverpod controllers/providers own view state, `go_router` owns navigation/guards, Dio owns HTTP, and `/shared` holds transport-safe DTOs/enums. Backend owns route parsing, validation, services, repositories, and parameterized SQL.

Planned top-level layout:

```text
backend/
  bin/migrate.dart
  migrations/001_initial_schema.sql
  routes/
  services/
  repositories/
  scripts/setup_postgres.sql
  .env.example
app/
  android/
  lib/core/
  lib/features/
shared/
  lib/
  test/
```

| Source page/module | Flutter destination |
|---|---|
| `index.html` + `script.js` | Guest landing/auth entry, login and forgot/reset-password routes; `AuthController` and `go_router` guest/auth redirects. |
| `signup.html` + `js/signup.js` | Account → About you → Recovery forms, then OTP verification; `SignupController`, validators, availability and security-question widgets. |
| `onboarding.html` + `js/onboarding.js` | Role-specific onboarding wizard and profile editor; completion provider, profile form widgets, availability/subject selectors. Signup-collected fields are prefilled/skipped where appropriate. |
| `dashboard.html` + `js/dashboard.js` | Authenticated shell with mobile navigation to Search, Requests, Messages, Notifications, and Profile; route guards replace cookie checks. |
| `js/auth.js` | Dio API/auth client, secure access/refresh token storage, serialized refresh-on-401, logout and auth-state providers. |
| `js/data.js` | Typed shared constants, subject/level/status labels, and app-side data definitions; no JS runtime/data module. |
| `js/search.js` | Explicit-submit Search page, filter bottom sheet, loading/error/empty/relaxed states, result cards, match explanation, and public profile preview; search/profile providers. |
| `js/profile.js` | My Profile, edit/completeness, avatar selection/upload; profile providers and `image_picker`. |
| `js/messages.js` | Incoming/outgoing Requests, conversations, Chat, session proposal cards/actions, and report/block entry points; request/chat/session providers. |
| `js/notifications.js` | Notifications page, unread badge, blocked-user management; notification/block providers. |
| `styles.css`, `dashboard.css`, `signup.css`, `onboarding.css` | Flutter `ThemeData`, color/spacing/type tokens, shared buttons/cards/forms; no Tailwind or CSS runtime. Tokens include cream `#F5EFE6`, soft cream `#FAF7F2`, border `#EADFCF`, orange `#DE5D35`, ink `#161514`, muted `#635E59`, error `#B3341A`, success `#3E7B4F`. |
| `/videos/*` | Ignore for now. |
| `/uploads/*` | Use image-picker multipart uploads and backend-served avatar URLs; no direct filesystem access. |

Settings/account controls should be reachable from Profile unless the user requests a separate tab. There is no source account-deletion API, so deletion is not implied by the page mapping.

## 4. Verified business rules

| Area | Verified rule and target requirement |
|---|---|
| Roles | Signup role is fixed to Student or Tutor. Source schema also has an admin role for privileged operations; it must never be selectable at registration. |
| Signup | Three stages: Account, About you, Recovery; require three distinct questions and answers. Persist user/profile/availability/recovery hashes in one transaction, then issue email OTP. Confirmation password must be required per docs (source currently has a blank-confirmation gap). |
| OTP | Six digits; HMAC-SHA256 with `OTP_PEPPER`; five-minute validity; maximum five verification attempts. Per-account resend wait is 60 seconds; IP resend cap is five per ten minutes. Existing/non-existing account responses are generic (rate-limit errors remain explicit). |
| Login/security | Require verified email. Scrypt password hash in source. Failed-login lockout tiers: 3 failures → 15 sec; 6 → 30 sec; 9 → 60 sec; 12 → 15 min; reset failure count after full lock. Apply 10 failed login attempts/IP/60 sec and account-specific lockout tiers; recovery answers are limited to 5 failures/IP and 5/account per 10 minutes. No CAPTCHA (approved): this avoids a browser/WebView challenge but is less effective against distributed automation. Write security events. |
| Reset | Reset token SHA-256 digest; 30-minute expiry. Recovery answers are normalized and one-way hashed; where the three answers exist, require them. Failed answers limited to five per 10 minutes per IP/account. Forgot response is generic. |
| Search | No suggestions/results before explicit submit. Hard filters include opposite role, compatible format, specified subject, requested availability overlap, optional budget/rate and optional distance. Score weights: subject/level 35%, availability 20%, budget 15%, distance 15%, style/goal 15%. Bands: Excellent ≥85, Good ≥70, Fair ≥50, Low <50; show Low only when no result reaches Fair. Return score/band/reasons/overlap/warnings/breakdown/pagination. |
| Search location/privacy | Barangay-level/coarse location only; distance is rounded to 100 m; never return exact coordinates. Public preview must omit contact/private fields; source exposes some fields only to owner or accepted match. |
| Request lifecycle | `pending`, `accepted`, `declined`, `cancelled`, `expired`; seven-day expiry; five requests/day; at most one pending request per user pair in either direction. Enforce pair uniqueness and limits transactionally to avoid race conditions. |
| Conversation/chat | A conversation row is created only after acceptance (not while pending). Chat is unavailable before that. Text max 2,000 characters; 30 messages/minute; text and system messages, unread counts, and read markers persist. |
| Sessions | Propose, accept, decline, reschedule, cancel, complete with participant/role/state validation. Source allows decline/cancel while blocked, unlike a broad reading of “pause session actions”; preserve unless approved otherwise. |
| Reports/blocks | Reports may reference a conversation. Blocks hide the pair from both searches, cancel pending requests, lock shared chats, and pause session actions subject to source exceptions. Report-and-block endpoint/atomicity is not currently represented as one Flask route. |
| Notifications/analytics | Persist both in the database; notifications are user-scoped with read/unread counts. Analytics payloads are bounded and must not include passwords, tokens, recovery answers, or exact coordinates. |
| Demo data | Four tutors and four students from `mock/seed.json`; password `demo1234`; addresses end `@example.test`. A reset must affect only seeded demo-domain accounts, never non-demo users. |
| Email/avatar | Development OTP/reset output goes to backend console and `outbox.log`; SMTP is optional through backend `.env`. Avatars are multipart uploads, stored on host disk and served by URL. |

### Scoring parity details

Port `evaluation.py` against the nine queries in `mock/evaluation_labels.json`, preserving the Flask weights, thresholds, tie-breaking, filters, and result explanation fields. The approved behavior retains the source's automatic distance relaxation when fewer than three candidates remain and reports it in `relaxedFilters`. Style/goal are scoring dimensions, not hard filters. Keep scoring in a pure, testable Dart module separate from database access.

## 5. Mobile replacement decisions

| Concern | Planned direction |
|---|---|
| Cookie sessions / CSRF | Bearer JWT access + rotating refresh token. Persist securely with `flutter_secure_storage`; coordinate concurrent 401 refreshes; retry original requests once; clear credentials and route to login if refresh fails. Revoke/rotate refresh tokens server-side. Access/refresh lifetimes remain open. |
| API address | `String.fromEnvironment('API_BASE_URL', defaultValue: 'http://10.0.2.2:8080')`; override with `--dart-define=API_BASE_URL=http://<PC-LAN-IP>:8080` on a physical device. Backend binds `0.0.0.0`; PostgreSQL/backend stay on the PC. |
| Android networking | Add INTERNET permission. Permit cleartext HTTP only in Android debug configuration for local development; release remains HTTPS-only. Do not enable Windows desktop or web. |
| CAPTCHA | No mobile implementation before approval. Recommendation: initially rely on source lockout tiers plus IP/account rate limiting. This avoids embedding the browser-oriented reCAPTCHA v2 flow and its WebView/accessibility/Google integration complexity, but provides less protection against distributed automation. Alternative is a WebView-based challenge with greater implementation and maintenance cost. |
| Theme | Build Flutter `ThemeData` and reusable mobile widgets from the CSS palette/design tokens above. Prefer native Flutter controls and low-data local assets; do not port Tailwind/CSS or depend on remote fonts for core rendering. |
| Email | Dev console + append-only `outbox.log`; optional SMTP configured only in backend `.env`. Commit `.env.example`, ignore `.env`; keep all DB credentials, OTP pepper, JWT signing key, and SMTP secrets off-device. |
| Avatar | `image_picker` → multipart Dio request → backend validation/storage → returned URL. |
| Chat polling | Poll only while Chat is visible and app is foregrounded; pause when leaving/backgrounding and avoid overlapping requests. The precise interval should be confirmed; recommendation is 5 seconds. |
| PostgreSQL/migrations | PostgreSQL 16 local Windows installation; no Docker. Plain numbered forward-only SQL migrations in `/backend/migrations`; small Dart runner applies unapplied files transactionally and records them. Setup SQL creates database and dedicated app login without committing a password. |
| Reference exclusion | Keep the reference subtree immutable for comparison, but exclude it from app/backend build and release packaging. Product-scope checks in Phase 8 scan `/backend`, `/app`, and `/shared`, not the read-only reference. |

## 6. Phased build order and verification

Each phase is a separate approval gate. After a phase, report changed files, analyzer/test results, exact manual verification, and wait for “continue”.

| Phase | Deliverable | Concrete verification |
|---|---|---|
| 0 — Scaffold | `/backend` Dart Frog, `/app` Android-only Flutter, `/shared` Dart package; `/health`; configurable API base URL; debug-only cleartext and INTERNET permission. No database/auth feature work. | In backend, run `dart_frog dev --hostname 0.0.0.0 --port 8080`; verify `curl.exe http://127.0.0.1:8080/health`. Run `flutter run -d emulator-5554 --dart-define=API_BASE_URL=http://10.0.2.2:8080`; app screen must display the actual `/health` response. Also run `dart analyze` in backend/shared and `flutter analyze` in app. Do not proceed until emulator connectivity succeeds. |
| 1 — Database | PostgreSQL setup SQL at `backend/scripts/setup_postgres.sql`, dedicated least-privilege app user, numbered migrations, Dart runner, all V1 tables/constraints/indexes and canonical subject seed. | From a fresh local PostgreSQL 16 database, run the setup SQL, then from backend run `dart run bin/migrate.dart` twice (second run is a no-op). Connect as app user and show `psql -d tutormatch -c "\dt"` table list; verify constraints/seed rows and run migration tests plus `dart analyze`/`dart test`. |
| 2 — Auth backend | Signup/OTP/resend/verify/login/reset/recovery questions, security events, exact lockout/rate limits, JWT access/rotating refresh/logout. Include tests for transaction rollback, OTP expiry/attempts/HMAC, enumeration-safe responses, each lockout tier, verified-only login, answer/token expiry, refresh rotation/reuse, and password validation. | `dart test` with fake clock, deterministic mailer and local PostgreSQL integration tests; use `curl.exe` against backend to complete signup → OTP → login → refresh → logout → reset flows. Confirm generic resend/forgot responses and rate-limit exceptions. |
| 3 — Profiles + search | Onboarding/profile persistence, subjects, availability, avatar upload, public profile projection, role-aware search endpoints, pure scoring/evaluation module, automatic distance relaxation, and Dart demo seeder. | Run plain `dart test`; run the evaluator against `mock/evaluation_labels.json` and compare all nine queries/metrics with the Flask baseline. Test hard filters, score bands/reasons, blocks, pagination, role isolation, location rounding/privacy, and relaxation notice. Seed demo data twice and verify idempotence; verify `--reset` preserves `test1@example.test`. |
| 4 — Requests/chat/safety backend | Requests, conversations/messages/read markers, sessions, reports/blocks, notifications, and analytics. | `dart test` transition/race/rate-limit/privacy cases; two demo users exercise request → accept → conversation → message/read → session flow. Verify pending chat is absent, five/day and 30/minute limits, seven-day expiry, and block effects. |
| 5 — Flutter foundation + auth | Feature structure, ThemeData, Dio refresh interceptor, secure storage, Riverpod, `go_router` guards/splash; signup (3 steps + OTP), login, forgot/reset, onboarding wired to real API. | `flutter analyze`, `flutter test`, then `flutter run -d emulator-5554 --dart-define=API_BASE_URL=http://10.0.2.2:8080`. Verify real signup/login, secure token persistence, forced 401 refresh, refresh failure to login, onboarding completion, and no secret in app config. |
| 6 — Main app | Dashboard, explicit-submit search (loading/error/empty/relaxed states), match explanation, public profile preview, my profile/edit, incoming/outgoing requests, notification badge. | `flutter analyze`/`flutter test` plus emulator walkthrough against backend. Verify opening Search issues no search request until submit, pagination and all result states, private fields absent, request actions and unread badge update. |
| 7 — Chat + safety | Conversation list, active-screen polling chat, session proposal cards/flows, report/block/unblock. | Flutter/backend tests and two-account emulator walkthrough. Verify no pre-accept conversation/chat, polling pauses off-screen/background, read markers/unread counts, all session transitions, report, block effects, and unblock. |
| 8 — Final pass | Remove unused code, root README with PostgreSQL/backend/emulator setup and demo walkthrough, known gaps vs original. Confirm Android-only product build and source exclusion. | Run `dart analyze`, backend/shared `dart test`, `flutter analyze`, `flutter test`, and Android emulator end-to-end walkthrough with demo accounts. Inspect final migrations/table list and build a release Android artifact; verify release has no cleartext allowance and product directories contain no Python/MySQL-driver/JavaScript/HTML/Tailwind implementation. Keep reference immutable and excluded. |

## 7. Windows setup checklist

1. Install/check Flutter **3.47.8 stable**, Dart bundled with it, Android Studio, Android SDK **36**, and emulator **Medium_Phone_API_37.0** (`emulator-5554`). Run `flutter doctor -v`, `flutter devices`, and `adb devices`; resolve SDK/licenses before Phase 0.
2. Do not enable Flutter Windows desktop or web targets. Create/build only Android (`--platforms android`) and test using `flutter run -d emulator-5554`.
3. If Gradle/AGP/Kotlin compatibility appears, use the versions/templates supported by the installed Flutter SDK and report the conflict. Do not silently downgrade the emulator API.
4. PostgreSQL is already installed on this PC. Use PostgreSQL **16 or newer**; no Docker. Do not install or reconfigure PostgreSQL for Phase 0 or touch its data. Verify it later with `psql --version` and `pg_isready` only.
5. Install/verify Dart Frog CLI (`dart pub global activate dart_frog_cli` if not available), then confirm `dart_frog --version` and `dart_frog dev --help`. Ensure its pub-cache executable directory is on PATH.
6. Create the local `tutormatch` database and dedicated app user using the Phase 1 setup SQL. Supply the password at execution time; never put it in source control. Configure `/backend/.env` from `.env.example`, with DB URL, OTP pepper, JWT signing key and optional SMTP values. Ignore `.env`.
7. Start backend on `0.0.0.0` and port `8080`. Emulator API default is `http://10.0.2.2:8080`; for physical Android devices use the PC's reachable LAN IP and an appropriate Windows Firewall rule. Never configure the app to connect to PostgreSQL directly.
8. Verify Android INTERNET permission and debug-only HTTP allowance; verify release manifest/config does not permit cleartext.
9. Keep `outbox.log` and local uploaded avatars as runtime data, not committed secrets/source assets. The demo seeder's reset scope is restricted to fixture accounts ending in `@example.test`.

## 8. Open questions — approval needed before implementation choices are frozen

1. **Mobile CAPTCHA:** Approve the recommendation to omit reCAPTCHA initially and rely on lockout/rate limiting, or require a WebView challenge? No CAPTCHA implementation starts before explicit approval.
2. **Password hashing:** Preserve source scrypt or follow the API document's bcrypt wording? Recommendation: scrypt to match actual Flask behavior.
3. **JWT policy:** What access-token and refresh-token lifetimes are required? Recommendation (if no policy exists): short-lived access token and a longer-lived rotating refresh token, with server-side digest storage, family revocation and reuse detection.
4. **API IDs:** Keep source numeric IDs in JSON or adopt opaque/prefixed IDs from API examples? PostgreSQL storage remains BIGINT identity either way.
5. **Search distance relaxation:** Preserve source's automatic distance relaxation when fewer than three matches remain (with a visible notice), or follow the docs and require the user to confirm broader filters?
6. **V1.5 scope:** Keep saved profiles, reviews and tutor verification out of the initial phases, as absent from the implemented schema/routes, or add approved API/schema/screens?
7. **Account deletion:** Is account deletion required? There is no Flask endpoint or retention/deletion policy to port.
8. **Report-and-block:** Should report and optional block be atomic in one request, or remain separate actions like the source endpoints? Recommendation: atomic when the user explicitly selects both.
9. **Chat polling:** Approve a 5-second foreground-only interval, or specify another cadence?
10. **Blocked session actions:** Preserve source's ability to decline/cancel while blocked, or enforce the stricter rule that every session action pauses?
11. **Onboarding/search compatibility:** The API contract examples use opaque IDs and the docs' search-relaxation rules differ from implementation; confirm whether docs or actual Flask behavior is authoritative wherever these conflicts remain.

No Step 2 work should begin until the user approves this plan and resolves the choices needed for the affected phase.

## Decisions made

These decisions supersede the open choices in Section 8:

1. **No reCAPTCHA.** The app and API will rely on source account lockout tiers (3/15 sec, 6/30 sec, 9/60 sec, 12/15 min), a 10-failed-login/IP/60-second limit, and recovery-answer limits of 5/IP and 5/account per 10 minutes. Tradeoff: rate limits and lockouts are less effective against distributed automation than reCAPTCHA v2, but avoid the browser/WebView challenge and its accessibility, maintenance, and integration complexity for the Android app.
2. **Keep scrypt.** Password, OTP, and recovery behavior will preserve source-compatible scrypt where applicable. A representative login password-hash verification must complete in under approximately 1 second on the development PC; if it does not, report that result before selecting an alternative.
3. **JWT lifetime and rotation.** Access tokens expire after 15 minutes. Refresh tokens expire after 30 days, rotate on refresh, are stored by digest/hash only, and support reuse detection/family revocation.
4. **JSON IDs are numeric.** PostgreSQL may use `BIGINT` identity keys and API payloads expose numeric IDs; opaque/prefixed JSON IDs are excluded.
5. **Automatic distance relaxation.** Preserve source behavior: when fewer than three search results remain, relax distance and return a visible `relaxedFilters` notice in the Flutter UI.
6. **V1.5 exclusions.** Saved profiles, reviews, and tutor verification are excluded until separately approved.
7. **No account deletion.** The migration will not add an account-deletion endpoint or deletion behavior.
8. **Atomic report-and-block.** If the user selects both actions, report and block execute atomically.
9. **Chat polling.** Poll every five seconds only while Chat is visible and the app is foregrounded.
10. **Blocked session actions.** Preserve source behavior: decline and cancel remain allowed while blocked.
11. **Authority and validation.** Flask behavior is authoritative where it conflicts with the docs, except password confirmation, which must be required and must match the password as documented.

### Deviations from source

- **Availability overlap validation (Phase 3a):** profile writes reject partially overlapping weekly slots. Flask validates each slot's day and start/end order and removes exact duplicates, but does not reject partial overlaps. This stricter validation is intentional because it was explicitly required for the PostgreSQL implementation; search-time overlap calculation still merges intersecting intervals as Flask does.
- **Atomic report-and-block (Phase 4b):** Flask exposes report and block as separate requests. Per Decision 8, the Dart API also accepts `"block": true` on a report request and commits both effects atomically when selected.
- **Analytics rate limiting (Phase 4b):** the source validates the event whitelist and limits the sanitized payload to 4,000 bytes but has no event-specific rate limiter. The Dart implementation preserves that behavior rather than adding an undocumented per-event threshold.
