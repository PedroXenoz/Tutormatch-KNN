# TutorMatch backend

## PostgreSQL setup

PostgreSQL 18.6 or a newer PostgreSQL release is already expected on this PC. No Docker is required.

Create the databases and dedicated application role. Replace the angle-bracket text in your own terminal; never paste the password into chat or source control.

```powershell
cd C:\Users\John Russel\Desktop\TutorMatch_Flutter
& "C:\Program Files\PostgreSQL\18\bin\psql.exe" `
  -U postgres `
  -v app_password="<type the app password here>" `
  -f backend/scripts/setup_postgres.sql
```

The setup SQL rerun is safe. It uses `WHERE NOT EXISTS` plus `\gexec` for database and role creation, and it reapplies role grants/default privileges. It does not contain a password.

Copy `backend/.env.example` to a gitignored `backend/.env`. Keep `DB_USER=tutormatch_app` and `DB_PASSWORD` set to the app-role password for runtime. `bin/migrate.dart` uses only `MIGRATE_DB_USER` (defaults to `postgres`) and `MIGRATE_DB_PASSWORD` for schema changes. Set the latter to the PostgreSQL migration role's password locally; it has no insecure default and is never read from `DB_PASSWORD`. Never put a password in the committed example file.

## Apply migrations to the test database

The migration command accepts `--db` and restricts it to `tutormatch` or `tutormatch_test`.
With `MIGRATE_DB_USER=postgres` (or omitted) and `MIGRATE_DB_PASSWORD` for the PostgreSQL role in `backend/.env`, run:

```powershell
cd C:\Users\John Russel\Desktop\TutorMatch_Flutter\backend
dart run bin/migrate.dart --db tutormatch_test
```

This applies `001_initial_schema.sql` and `002_subject_seed.sql` to `tutormatch_test` only.

## Run migrations

Run the migrations in the backend directory:

```powershell
cd C:\Users\John Russel\Desktop\TutorMatch_Flutter\backend
dart run bin/migrate.dart
dart run bin/migrate.dart
```

The first run applies numbered migrations. The second run reports no pending migrations. An already-applied migration with changed SQL fails with a checksum mismatch.

`002_backfill_name_parts.py` was a legacy upgrade helper for an existing MySQL database whose rows predated first/middle/last name columns. It does not matter for a fresh PostgreSQL database: `001_initial_schema.sql` already includes `first_name`, `middle_name`, and `last_name` and signup fields. The migration is not ported or executed.

## Verify

```powershell
cd C:\Users\John Russel\Desktop\TutorMatch_Flutter\backend
dart analyze
dart test
& "C:\Program Files\PostgreSQL\18\bin\psql.exe" -d tutormatch -c "\dt"
& "C:\Program Files\PostgreSQL\18\bin\psql.exe" -d tutormatch -c "SELECT COUNT(*) FROM subjects;"
& "C:\Program Files\PostgreSQL\18\bin\psql.exe" -d tutormatch -c "\d users"
& "C:\Program Files\PostgreSQL\18\bin\psql.exe" -d tutormatch -c "\d match_requests"
```

Plain `dart test` discovers all `*_test.dart` suites under `test/`, including
the nested auth, profile, search, and route suites. PostgreSQL integration
tests must use `tutormatch_test`; they must never target runtime `tutormatch`.
Set these test-only values in `backend/.env` (or the process environment):

```powershell
$env:TEST_DB_NAME='tutormatch_test'
$env:TEST_DB_HOST='localhost'
$env:TEST_DB_PORT='5432'
$env:TEST_DB_USER='tutormatch_app'
$env:TEST_DB_PASSWORD='<the local tutormatch_app password>'
$env:TEST_DB_SSLMODE='disable'
dart test
```

Keep runtime `DB_NAME=tutormatch` unchanged. The test helpers prefer
`TEST_DB_HOST`, `TEST_DB_PORT`, `TEST_DB_USER`, `TEST_DB_PASSWORD`, and
`TEST_DB_SSLMODE`; if host, port, user, password, or SSL mode is omitted, the
helpers fall back to the corresponding `DB_*` setting. Set
`TEST_DB_PASSWORD` locally to the same least-privilege app-role password as
`DB_PASSWORD`; never put a real password in `.env.example` or source control.
Migration credentials are never used by tests. Migration-runner and route unit
tests do not connect to PostgreSQL.

## Phase 2a: signup and email verification

The backend reads `OTP_PEPPER` from its gitignored `.env`. Keep the generated
value private and do not rotate it while valid verification codes exist.
Development email is enabled by default: OTP messages are printed in the
backend terminal and appended to `backend/outbox.log`. Optional SMTP delivery
uses `MAIL_DEV_MODE=false`, `MAIL_SERVER`, `MAIL_PORT`, `MAIL_USE_SSL`,
`MAIL_USERNAME`, and `MAIL_PASSWORD`; a failed SMTP send is written to the
outbox and reported as `emailSent: false`.

Run the backend from its directory so it loads `backend/.env`:

```powershell
cd C:\Users\John Russel\Desktop\TutorMatch_Flutter\backend
dart_frog dev --hostname 0.0.0.0 --port 8080
```

In another PowerShell terminal, send `POST /api/auth/register` with the JSON
contract in `reference/TutorMatch_Referrence-master/docs/02-api-contract.md`.
Then read the six-digit OTP from the backend terminal or `outbox.log` and call:

```powershell
curl.exe -X POST http://127.0.0.1:8080/api/auth/verify-email `
  -H "Content-Type: application/json" `
  -d '{"email":"your-test-address@example.test","otp":"123456"}'
```

To resend, call `POST /api/auth/resend-otp` with `{"email":"..."}`. It returns
the same generic `202` response for existing and unknown accounts; IP rate
limit errors remain explicit. Signup, OTP expiry, and verification tests use
only `tutormatch_test` and can be run with `dart test` from `backend`.

Phase 2a intentionally does not implement login, lockout tiers, JWT issuance,
refresh-token rotation, logout, or password reset; those belong to Phase 2b.

## Phase 2b: login, sessions, and password reset

The backend issues 15-minute access JWTs and rotating 30-day refresh JWTs.
Refresh-token digests are stored in PostgreSQL; reuse of a rotated token revokes
its token family. Logout revokes the refresh token associated with the access
token, and password reset increments `session_version` to invalidate existing
sessions.

Implemented endpoints:

- `POST /api/auth/login` and `POST /api/auth/refresh`
- `POST /api/auth/logout`, `GET /api/auth/me`, and `GET /api/session/ping`
- `POST /api/auth/forgot-password`, `GET /api/auth/reset-context`, and
  `POST /api/auth/reset-password`
- `GET /api/auth/security-questions` and `GET/PUT /api/me/security-questions`

Login requires a verified email. Incorrect email/password responses are
generic. Failed login tiers lock the account after failures 3, 6, 9, and 12
for 15 seconds, 30 seconds, 60 seconds, and 15 minutes respectively. Requests
during an active lockout return HTTP 423. Login also limits failed attempts to
10 per IP per 60 seconds. No reCAPTCHA is used: lockout tiers and IP/account
rate limits are the approved capstone approach, with less resistance to
distributed automation than CAPTCHA.

Development password-reset links are printed by the backend and appended to
`outbox.log`. Treat those links as secrets. Run `dart analyze` and `dart test`
from `backend`; database-backed tests require `TEST_DB_NAME=tutormatch_test`
and use that database only.

## Phase 3a: subjects, profiles, onboarding, and avatars

The backend exposes the reference subject and level lookups:

- `GET /api/subjects?q=<text>` and `GET /api/levels` (public lookup routes)
- `GET /api/me/profile`, `PATCH /api/me/profile`, and
  `GET /api/me/completeness` (Bearer access token required)
- `GET /api/profiles/<numeric-profile-id>` (Bearer access token required)
- `POST /api/me/photo` as multipart form-data with a `photo` file
- `GET /uploads/avatars/<generated-filename>` serves uploaded avatars

Profile updates save scalar fields, subjects, and availability together in a
database transaction. Subject IDs and level values are validated, and weekly
time ranges must be valid and non-overlapping. Overlap rejection is an
explicit Phase 3a requirement; otherwise, completeness weights, validation
limits, and the public profile projection follow the Flask implementation.
Location output is limited to barangay and city; distance is approximate and
rounded to 100 metres when both areas have known Cabadbaran centroids. Phone
and exact address are only exposed to the owner or an accepted match when the
corresponding visibility flag allows it. Either direction of a block hides the
public profile.

Avatar uploads accept JPEG, PNG, or WebP, up to 1 MiB. The server verifies the
file signature in addition to the submitted MIME type, generates the filename,
and stores files in `backend/uploads/avatars`; the client filename is never
used. Replacing an avatar removes the old generated file after the profile
update commits.

Verify Phase 3a from `backend` with `dart analyze` and `dart test`. Integration
tests are restricted to `tutormatch_test`. For an HTTP smoke check, start
`dart_frog dev --hostname 0.0.0.0 --port 8080`, then use an authenticated
account to call the profile/completeness endpoints and upload a small image
with `curl.exe -F "photo=@small.png;type=image/png"`.

## Phase 3b: search, scoring, and demo data

Search is explicit and role-scoped: students call `GET /api/search/tutors`;
tutors call `GET /api/search/students`. Both require a Bearer access token.
Supported filters include keyword, subject/level, format, role-specific
budget/rate, availability, distance, style, goal, sorting, and pagination.
The pure `lib/search/search_engine.dart` module applies hard filters before
scoring and returns the source match fields. When fewer than three results
remain inside a requested distance, it preserves the source's automatic
distance relaxation and reports `relaxedFilters: ["distance"]`.

Run the demo seeder from `backend` against the runtime database configured by
`DB_*` in `.env`:

```powershell
dart run bin/seed_demo.dart
dart run bin/seed_demo.dart
```

Both runs are idempotent and create/update the eight fictional accounts from
the read-only `reference/TutorMatch_Referrence-master/mock/seed.json` fixture
with password `demo1234`. Add `--reset` only when you want to delete existing
`@example.test` users first; `test1@example.test` is explicitly preserved.
The seeder does not use migration credentials.

Run the offline evaluator against the same seed and nine relevance labels:

```powershell
dart run bin/evaluate_search.dart
```

It reports mean P@1, P@3, P@5, and MRR for current weighted scoring,
subject-only, popularity, and fixed-seed random rankings. The evaluator reads
the reference JSON fixtures without modifying them. Search scoring,
hard-filter, relaxation, block, role, pagination, and evaluator-regression
tests are part of the plain `dart test` suite; database-backed tests continue
to use only `TEST_DB_NAME=tutormatch_test`.

## Phase 4a: requests, conversations, messages, and notifications

Authenticated routes implement:

- `POST/GET /api/requests` and `PATCH /api/requests/:id`
- `GET /api/conversations`, `GET /api/conversations/:id`,
  `GET/POST /api/conversations/:id/messages`, and
  `PATCH /api/conversations/:id/read`
- `GET /api/notifications`, `PATCH /api/notifications/:id/read`, and
  `PATCH /api/notifications/read-all`

Requests are limited to opposite-role pairs with complete profiles. Pending
requests expire after seven days; a sender may create at most five requests in
the preceding 24 hours, and the database enforces one pending request per pair
in either direction. Accepting a request transactionally creates its
conversation and initial system message. Concurrent accepts serialize on the
request row. Messages are text-only, limited to 2,000 characters and 30 per
sender per rolling minute. Conversations, messages, and notifications are
participant-/owner-scoped, with cursor pagination and read markers.

The shared block-pair check is wired into request creation, request acceptance,
and message sending. Conversation detail reports directional block state and
read-only status. Full block and session-proposal actions are documented below.
The source's conversation-list handler currently ignores its `tab` query
parameter, so the Dart route likewise preserves that behavior.

Interaction integration tests use only `tutormatch_test`, configured with
`TEST_DB_NAME=tutormatch_test` and the test-only `TEST_DB_*` credentials
described above. Run the entire backend suite with `dart test`.

## Phase 4b: sessions, reports, blocks, and analytics

Authenticated routes implement:

- `POST/GET /api/sessions` and `PATCH /api/sessions/:id`
- `POST /api/reports` and `POST /api/conversations/:id/report`
- `POST /api/blocks/:userId`, `DELETE /api/blocks/:userId`,
  `GET /api/blocks`, and `POST /api/conversations/:id/block`
- `POST /api/events` and admin-only `GET /api/analytics/summary`

Session proposals require an active accepted conversation. Durations are
30/60/90/120 minutes; only the other participant may accept or decline, either
participant may reschedule or cancel an open proposal, and only accepted
sessions can be completed. Proposal and transition writes include their system
messages, notifications, and analytics events in the same transaction.

Reports accept the six source categories and optional details up to 1,000
characters. A caller may request an atomic report-and-block by adding
`"block": true` to either report request. This composes the existing report
and block effects in one database transaction; an error in either part rolls
both back. Repeated reports remain allowed, matching the source.

Blocks are directional records, but their effects apply to the pair in either
direction: search and public profile access are hidden, pending pair requests
are cancelled, shared conversations become read-only, and further requests
are refused. Unblocking removes only the caller's block, does not restore
cancelled requests, and reopens shared conversations only if the other party
has not also blocked the caller. Session actions pause while blocked, except
decline and cancel, which remain allowed to preserve the Flask behavior and
Decision 10 in `MIGRATION_PLAN.md`.

Event names are restricted to the source whitelist. Payloads are sanitized
recursively and rejected when the sanitized JSON exceeds 4,000 bytes. Flask
does not impose a separate per-event rate limit; the Dart endpoint does not
invent one. Analytics summaries are aggregates and are available only to an
active admin account.

The Phase 4b fake-clock integration tests use only `tutormatch_test`. Run
`dart analyze`, plain `dart test`, and `dart_frog build` from `backend` before
manual verification.