# Archived: TutorMatch Flask Port Plan

This is a historical implementation record. Current folder locations and
setup instructions are documented in the root README and `docs/setup/`.

**Status: Phase 5 implementation complete; database-backed verification is pending**

## Source inputs located

The original project is supplied at
`C:\Users\pedro\Documents\TutorMatch_Referrence.zip`. It contains the requested
Flask files, `docs/02-api-contract.md`, `schema.sql`, data-model/evaluation
notes, and fixtures. The ZIP was inspected and the source files were copied
into `/backend_flask`.
Nothing was extracted into or changed in `/reference`, `/backend`, or `/app`.

The original MySQL `schema.sql` is useful as source documentation only. The
port will use the existing PostgreSQL schema in `/backend/migrations` as
instructed and will not copy, execute, or modify the MySQL schema.

## 1. MySQL audit and PostgreSQL replacements

The implementation will not use a `DATABASE_URL` string or ad hoc shell
rewrite. It will use `psycopg` v3, dictionary rows, `%s` placeholders, UTC
`datetime` values, and a connection built from `backend_flask/.env`.

The source audit covered executable SQL and DB access in:

- `app.py`
- `security.py`
- `evaluation.py`
- `seed_demo.py`

The MySQL-specific constructs and replacements found are:

| File and source location | MySQL-specific construct | PostgreSQL replacement |
|---|---|---|
| `app.py`: `send_verification_code` (L404), `send_password_reset` (L451), `update_last_login` (L607), `auth_verify_email` (L3090, L3108, L3143–3149), `auth_reset_password` (L3291, L3398–3407), `_expire_pending_requests` (L4391–4392), request/message/notification/session read markers (L5186, L5535, L5550, L5923), `analytics_summary` (L6269), and `create_admin` (L6392) | MySQL UTC clock function `UTC_TIMESTAMP()` | Bind aware `datetime.now(timezone.utc)` values or use `CURRENT_TIMESTAMP` against `TIMESTAMPTZ`; use the existing schema's timestamp types and UTC semantics consistently |
| `app.py`: `_expire_pending_requests` (L4392) and `analytics_summary` (L6269) | `UTC_TIMESTAMP()` with MySQL `INTERVAL 30 DAY` in the latter | Bind an aware UTC cutoff, or use `CURRENT_TIMESTAMP - INTERVAL '30 days'` |
| `app.py`: `update_request` (L5190), notification handling (L5470), and `update_session` (L5926–5927) | `JSON_UNQUOTE(JSON_EXTRACT(payload, '$.requestId'/'$.conversationId'/'$.sessionId'))` | With the existing `JSONB` payload column, use `payload ->> 'requestId'`, `payload ->> 'conversationId'`, or `payload ->> 'sessionId'`; cast/compare IDs consistently |
| `app.py`: `auth_register` (L2815, L2851), `update_my_profile` (L4044), `create_request` (L4951), `update_request` (L5090), `send_message` (L5391), and `create_session` (L5663) | `cursor.lastrowid` | Add `RETURNING id` to each ID-producing `INSERT`, then read the returned row |
| `app.py`: `_report_response` (L6013) and `create_admin` (L6389) | `db.execute` returns PyMySQL `cursor.lastrowid` for callers that need the ID | Add `RETURNING id` and have the helper fetch it; keep non-ID writes execute-only |
| `app.py`: duplicate registration race | Checks exception text for `"Duplicate entry"` | Catch `psycopg.errors.UniqueViolation` / SQLSTATE `23505` and map the specific email constraint to the existing `409 CONFLICT` response |
| `app.py`: block insertion | `INSERT IGNORE INTO blocks ...` | `INSERT ... ON CONFLICT (blocker_id, blocked_id) DO NOTHING` using the existing unique constraint |
| `security.py`: `now_utc()` | Returns naive UTC for MySQL `DATETIME` | Return an aware UTC datetime and bind to `TIMESTAMPTZ`; ensure comparisons and serialized timestamps use UTC |
| `evaluation.py` | No MySQL-only SQL syntax found. `%s` parameter markers and standard SELECT/aggregate statements are portable. | Keep `%s`; adapt only table/column names if required by the existing PostgreSQL schema and use dict-row access |
| `seed_demo.py`: `_ensure_subjects` (L65), `_upsert_profile` (L203, L216), and `app.py` block creation (`_block_response`, L6074) | `INSERT IGNORE` | `INSERT ... ON CONFLICT (...) DO NOTHING` using the actual existing unique keys |
| `seed_demo.py`: `_upsert_user` (L88, L105) | `UTC_TIMESTAMP()` | Bind aware UTC datetimes or use `CURRENT_TIMESTAMP` with the existing `TIMESTAMPTZ` columns |
| `seed_demo.py`: `_upsert_user` (L101) and `_upsert_profile` (L187) | `db.execute`'s `lastrowid` and `cursor.lastrowid` | Add `RETURNING id` and fetch returned IDs |
| `seed_demo.py`: reset deletion | Variable count of `%s` placeholders built from a fixed placeholder string | Keep positional `%s` placeholders with psycopg; values remain parameters, not interpolated SQL |

The audit also confirms `%s` is already used throughout these source files, so
placeholder conversion is not needed. Keep `%s` under psycopg v3; never
interpolate values. `LIMIT ... OFFSET ...`, `COALESCE`, `FOR UPDATE`, joins,
aggregates, and ordinary parameterized comparisons are portable and do not
need dialect rewrites.

The source adapter `db.py` itself uses PyMySQL, `DictCursor`, `SET time_zone`,
short-lived connections, and `cursor.lastrowid`. Replace it with psycopg v3
using `dict_row`, configured connection arguments from `backend_flask/.env`,
and transaction contexts. `SET TIME ZONE 'UTC'` may be used for session
consistency, but application datetime values must still be timezone-aware.
Remove `PyMySQL`; add the psycopg v3 dependency.

The MySQL `schema.sql` additionally contains MySQL identity/`DATETIME` update
syntax and `INSERT IGNORE` seed SQL; it must not be used as a migration. The
existing PostgreSQL migrations are the schema authority.

The following general translation rules apply where a source expression
requires them:

| MySQL/legacy construct | PostgreSQL replacement |
|---|---|
| MySQL `NOW()` / `UTC_TIMESTAMP()` | Aware UTC Python datetime or `CURRENT_TIMESTAMP` with `TIMESTAMPTZ` |
| `JSON_EXTRACT` / `JSON_UNQUOTE` | PostgreSQL JSONB operators such as `payload ->> 'requestId'` |
| `.lastrowid` | `INSERT ... RETURNING id` and `fetchone()` |
| `INSERT IGNORE` | `ON CONFLICT (...) DO NOTHING` |
| MySQL duplicate-error text | PostgreSQL SQLSTATE/typed exception |
| MySQL connection timezone | `SET TIME ZONE 'UTC'` plus aware UTC values |
| MySQL dictionary cursor | psycopg v3 `dict_row` |
| `%s` parameters | Preserve `%s`; values stay bound parameters |
| MySQL table/column assumptions | Map only to the existing `/backend/migrations` schema |

Database settings:

- Host: `DB_HOST`
- Port: `DB_PORT`
- Database: `DB_NAME=tutormatch`
- Application user: `DB_USER=tutormatch_app`
- Password: `DB_PASSWORD`
- SSL mode: `DB_SSLMODE=disable`
- Test database: `tutormatch_test`

Secrets and passwords are never documented in this plan or committed.
The test configuration must use a separate test database and must not seed or
alter `tutormatch`.

## 2. Cookie/CSRF-to-JWT migration design

### Remove

- Flask `session` reads/writes
- session secret storage for login state
- CSRF tokens and `/api/csrf`
- cookie authentication assumptions
- cookie/CORS credential behavior

### Bearer authentication

- Access JWT: 15 minutes, `typ=access`, `sub=user_id`,
  `sv=session_version`, unique JTI
- Refresh JWT: 30 days, `typ=refresh`, `sub=user_id`,
  `sv=session_version`, JTI and family ID
- Access and refresh signing use a server-only key from `.env`
- Store only SHA-256 digests of refresh tokens and their JTI/family metadata
- `Authorization: Bearer <accessToken>` on protected endpoints
- Logout accepts `refreshToken` in JSON and returns `204` with no JSON body
- Access tokens expire normally; `session_version` is checked by protected
  middleware and can revoke all sessions immediately

### Refresh rotation

1. Validate refresh JWT signature, type, expiry and session version.
2. Look up the refresh-token digest inside a transaction with row lock.
3. If no row is found, reject.
4. If the row is revoked/rotated/reused, revoke every token in its family.
5. Otherwise, rotate atomically: mark the old row rotated/replaced and insert
   the next digest/JTI in the same family.
6. Return `accessToken`, `refreshToken`, `tokenType="Bearer"` and
   `expiresIn=900`.

Concurrent refresh requests are handled transactionally, so only one sibling
rotation succeeds. The Dart Flutter client already serializes concurrent
refresh attempts and retries the failed original request once.

### Lockout and security

- Failed login tiers remain 3/6/9/12:
  15 seconds / 30 seconds / 60 seconds / 15 minutes
- OTP values are HMAC-SHA-256 digests with an OTP pepper
- OTP expiry is five minutes and five attempts maximum
- Password and recovery answers use a source-compatible one-way hash
- Password reset tokens are digests with 30-minute expiry
- Verification/login success returns the Flutter-required pair

## 3. Flutter response and field compatibility

### Already established Flutter requirements

The Flask implementation must match these app assumptions:

| Area | Flutter requirement |
|---|---|
| Login | `POST /api/auth/login` sends `email`, `password`, `remember` |
| Verify email | `POST /api/auth/verify-email` sends `email`, `otp` |
| Verify/login success | Top-level `accessToken`, `refreshToken`, `tokenType`, `expiresIn`, `user`, `onboardingRequired` |
| User shape | `user.id` numeric, `user.role`, `user.name`, `user.email` |
| Refresh | `POST /api/auth/refresh` receives `refreshToken`; success contains both new tokens |
| Session restore | `GET /api/auth/me` returns `user` and `onboardingRequired` |
| Logout | `POST /api/auth/logout` receives `refreshToken`; app accepts `204` |
| Unauthorized | Protected APIs use `Authorization: Bearer <accessToken>` |
| Registration | `POST /api/auth/register` sends the exact field set used by the signup screen |
| Registration fields | `role`, `firstName`, `middleName`, `lastName`, `email`, `password`, `confirmPassword`, `terms`, `birthdate`, `gender`, `phone`, `barangay`, `city`, `bio`, `availability`, `securityQuestions` |
| Resend OTP | `POST /api/auth/resend-otp` receives `email`; UI falls back to a local success message |
| Forgot password | `POST /api/auth/forgot-password` receives `email`; UI consumes `message` |
| Reset context | `GET /api/auth/reset-context?token=...`; UI consumes `required` and `questions[].key` |
| Reset password | `POST /api/auth/reset-password` receives `token`, `password`, `answers[].key`, `answers[].answer` |
| Errors | Dio reads `error.message`, `error.code`, and `error.fields`; Flask must retain this envelope |
| Media | Avatar URLs may be relative or absolute; the app resolves relative URLs against the API base |

### Confirmed Flask-to-Flutter differences and compatibilities

| Endpoint/behavior | Original Flask response or behavior | Flutter/Dart expectation | Port requirement |
|---|---|---|---|
| `POST /api/auth/login` | Returns `user` and `onboardingRequired`; no tokens. The user ID is numeric. | Flutter requires top-level `accessToken`, `refreshToken`, `tokenType`, `expiresIn`, `user`, `onboardingRequired`; parses numeric `user.id`. | Add exact JWT fields to the response; preserve the numeric user shape. |
| `POST /api/auth/verify-email` | Returns `user` and `onboardingRequired`; no tokens. | Same token pair and user/onboarding fields as login; Flutter saves tokens immediately. | Verify and issue the token pair in the same successful response. |
| `POST /api/auth/refresh` | Not implemented in Flask. | Flutter posts `refreshToken`, expects both new tokens, and retries the failed request once. | Add rotating refresh endpoint and exact token fields. |
| `POST /api/auth/logout` | Clears cookie session, requires CSRF on writes, returns `204`. | Flutter posts JSON `{ "refreshToken": ... }`, does not send CSRF/cookie credentials, and accepts `204`. | Revoke the supplied refresh token/family and return `204`; remove CSRF/cookie dependence. |
| Protected endpoints | Flask `login_required` reads cookie `session`; write requests pass CSRF checks. | Flutter sends `Authorization: Bearer <accessToken>`. | Replace session identity with Bearer access-token validation; preserve response bodies/statuses otherwise. |
| `GET /api/auth/me` | Returns `{user, onboardingRequired}` (plus compatible profile fields on `user`). | Flutter requires `user` and `onboardingRequired`. | Shape already compatible; require Bearer auth and keep these keys. |
| `POST /api/auth/register` | `201` with `{user, verificationRequired, emailSent, message}`. | Signup screen ignores the success body and navigates to OTP entry. | Existing response is usable; do not make signup auto-authenticated. Keep numeric IDs. |
| `POST /api/auth/login` CAPTCHA | Contract describes `captchaToken`; Flutter sends only `email`, `password`, `remember`. Source skips CAPTCHA without configured secret but rejects missing token if one is configured. | No CAPTCHA field or challenge flow in the Flutter app. | Do not require CAPTCHA for the mobile API; follow the existing migration decision to rely on lockout/rate limits. |
| Error responses | Flask uses `{error:{code,message,fields?}}`; validation generally uses HTTP 400. | Dio parses the same `error` envelope and field map. | Preserve envelope and field names; retain existing codes/statuses where behavior is unchanged. |
| IDs | Runtime Flask uses integer DB IDs despite opaque IDs shown in parts of the old contract. | Dart services and Flutter parse numeric IDs. | Expose numeric IDs; the old contract examples are not authoritative for representation. |
| `GET /api/me/profile`, profile detail | Flask wraps data as `{profile: ...}`. | Flutter reads `response['profile']`. | Wrapper matches. Preserve the owner/public privacy projection from Dart behavior. |
| Subjects/levels | Flask returns `{subjects:[...]}` and `{levels:[...]}`. | Flutter reads `subjects` and `levels`. | Wrappers match. |
| Avatar upload | Flask expects multipart `photo` and returns `201 {photoUrl}`. | Flutter uploads multipart field `photo` and reads `photoUrl`; it resolves relative media URLs. | Wrapper/field match; retain safe relative URL behavior and upload limits. |
| Search | Flask returns `query`, `total`, `page`, `limit`, `results`, `relaxedFilters`, `suggestions`. | Flutter consumes `results`, pagination keys, `relaxedFilters`, and `suggestions`. | Top-level shape matches; preserve Dart-required result fields and response privacy. |
| Request list/update | Flask returns paged `requests`; update includes `conversationId`. | Flutter consumes `requests`, `total`, and `conversationId`. | Required keys match; maintain numeric IDs and Dart status/transition rules. |
| Conversation list | Flask returns `conversations`, `total`, `page`, `limit`; ignores the Flutter's `tab=all` parameter. | Flutter reads `conversations` and `total`, always requests `tab=all`. | Shape matches. Ignore/accept `tab=all` compatibly; do not reject it. |
| Notifications | Flask returns `notifications`, `total`, `unread`, and `unreadCount`. | Flutter reads `notifications`, `total`, and `unreadCount` (fallback `unread`). | Shape matches. |
| Password reset | Flask returns generic forgot response and reset-context `{required,questions}`; reset completion returns `message`. | Flutter reads `message`, then `required` and `questions[].key`; posts token/password/answers. | Keep these fields and request names; reset success need not include a session. |
| Logout/notification mutations | Flask and Flutter both use empty `204` responses. | Dio's `delete`/`patch` callers do not require a JSON body. | Preserve no-body `204` responses. |
| Health | Flask source exposes `/api/health` returning `{ok:true}` or `{ok:false}`. | Flutter's configured base URL is for API calls; the requested target health route is `/health`, matching the current Dart server. | Add `/health`; it is a target addition, not a Flutter response mismatch. |

The original contract's opaque-ID examples and browser cookie/CSRF description
are stale relative to both the current Dart backend and the Flutter client.
The Dart routes/services under `/backend` remain the response-shape and rule
reference for all routes not listed as a difference above. Source Flask
business logic remains the baseline where compatible with that target.

## 4. Phase plan

### Phase 1: Database layer — complete

Tasks:

1. Create `/backend_flask` only after copying the original reference files.
2. Implement psycopg v3 connection management and dict rows.
3. Add `.env` loading and test database configuration.
4. Preserve `/backend/migrations` verbatim.
5. Replace all source MySQL SQL and `lastrowid` patterns.
6. Convert timestamps to UTC and JSON to native Python values.

Verification:

- Run `pytest`.
- Confirm test database selection and `%s` execution.
- Apply existing migrations against `tutormatch_test`.
- Verify key tables/constraints/subjects and no MySQL dialect in
  `app.py`, `security.py`, `evaluation.py`, or `seed_demo.py`.

Verification completed:

- Python compilation succeeded.
- Six pytest tests passed, including live PostgreSQL checks against
  `tutormatch_test`.
- Existing migrations `001_initial_schema.sql` and `002_subject_seed.sql`
  were applied to the previously empty `tutormatch_test` database only.
- Confirmed UTC-aware timestamps, JSONB round-tripping, `RETURNING id`,
  required schema tables, and seeded subjects.
- Confirmed no remaining MySQL SQL/driver/`lastrowid` patterns in the Python
  source files.

### Phase 2: Authentication — complete

Tasks:

1. Port signup, OTP, resend, verify, login, forgot/reset and security
   questions.
2. Implement JWT access/refresh using the existing `refresh_tokens` table and
   `users.session_version`; do not add or alter schema.
3. Add lockout, session_version, reuse detection and logout.
4. Remove cookie sessions and CSRF.

Verification:

- Run `pytest`.
- Exercise register → OTP → verify → login → refresh → logout.
- Exercise all lockout tiers and reset flows.
- Verify reuse revokes the refresh-family.
- Verify token lifetimes and exact Flutter fields.

Verification completed:

- Python compilation succeeded and all 14 pytest tests passed against
  `tutormatch_test`.
- Verified the signup → OTP → email verification → login flow and the exact
  Flutter token fields: `accessToken`, `refreshToken`, `tokenType`, and
  `expiresIn` (`900` seconds).
- Verified refresh rotation, reuse detection revoking the token family, and
  logout returning an empty `204`.
- Verified 3/6/9/12 login failure lockout tiers and counter reset after the
  15-minute lock.
- Verified security-question password reset invalidates existing access and
  refresh tokens via `session_version`; reset links cannot be reused.
- Verified protected routes accept bearer tokens without cookies/CSRF and
  responses do not set cookies. The `/api/csrf` endpoint was removed.
- Used the existing `refresh_tokens` table without changing migrations.

### Phase 3: Profiles, subjects, avatars, search and evaluation

Verification:

- Run `pytest`.
- Compare evaluation fixtures and metrics with the source.
- Test profile completeness, photo upload and search privacy/scoring.

Verification completed:

- Python compilation succeeded and all 19 pytest tests passed against
  `tutormatch_test`.
- Verified the Flutter profile payload, 90% required-profile completeness,
  strict validation, overlapping-availability rejection, and case-insensitive
  subject lookup.
- Verified avatar validation, replacement cleanup, persisted `photoUrl`, and
  the optional-photo completeness increase.
- Verified search response privacy and the Dart weighted-score contract,
  including the one-sided score and exact breakdown.
- Made search reason ordering and sort ties deterministic to match the Dart
  backend.
- Temporarily loaded the fictional seed into `tutormatch_test`, ran the Flask
  evaluator, and matched the Dart regression metrics: current/subject-only
  P@1 1.0, P@3 0.3703, P@5 0.2222, MRR 1.0; popularity P@1 0.5556 and MRR
  0.7778; random P@1 0.3333 and MRR 0.6667. Removed the temporary demo users
  and newly inserted subjects afterward; Phase 6 still performs the final
  `seed_demo.py --reset`.

Stop and report briefly.

### Phase 4: Interactions and administration

Implemented the interaction routes with Dart-aligned limits and transitions.
Session proposals now serialize against the shared conversation; message sends
check membership, blocks, and the per-user rate limit inside the write
transaction. Reports support the Flutter client's optional `block` flag, with
reporting, blocking, pending-request cancellation, conversation locking, and
analytics committed atomically. Analytics payloads now drop sensitive keys and
email/phone text; summary authorization and response fields remain admin-only.
Added `backend_flask/tests/test_interactions.py` for requests, chat, sessions,
safety, and analytics.

Verification:

- `py_compile` passed for the Flask app and the new Phase 4 test module.
- The database-free analytics sanitizer test passed.
- The Phase 4 integration tests were attempted but could not start because
  `tutormatch_test` rejected the configured local database user with
  `fe_sendauth: no password supplied`. No password was requested or displayed.
- After configuring the test database locally, rerun
  `python -m pytest backend_flask\tests`.

### Phase 5: Hosting, CORS and tests

Implemented CORS allowlisting for exactly `http://localhost` and
`http://127.0.0.1`, preserving bearer-token authorization without credential
cookies. The server defaults to `0.0.0.0:8080`, `/health` checks PostgreSQL,
and `/api/health` remains an alias. Updated the root and Flask READMEs and the
local `.env.example` defaults. Added `backend_flask/tests/test_hosting.py`;
the test configuration selects `tutormatch_test`.

Verification:

- `py_compile` passed for the Flask app and hosting tests.
- Seven database-free tests passed, covering CORS allow/deny, health behavior,
  and analytics payload sanitization.
- Database-backed Phase 4 tests remain blocked by missing local PostgreSQL
  authentication configuration. A live `curl` check was not run because the
  local server environment is not configured.

Phase 6 remains unstarted and awaits database-backed verification and approval.
No demo reseed or emulator/browser flow was run.

### Phase 6: Seed and end-to-end verification

Tasks:

- Run `python seed_demo.py --reset`
- Seed demo accounts as `*@example.test`, including the demo password
- Do not modify `/app`, `/backend`, or `/reference`
- Test on the emulator only if it is already running; do not start, stop, or
  taskkill it

Verification:

- Run `pytest`
- Curl the complete signup/login/refresh/logout flow where practical
- Verify Flutter against the already-running emulator and Chrome without
  changing Flutter code
- Verify reseeding, health and protected-route behavior

Stop and report briefly.

## 5. Protected and prohibited changes

The port will not modify or delete:

- `/backend`
- `/app`
- `/reference`

It will not start, stop or taskkill the emulator.
It will not ask for or print database, SMTP, JWT or OTP passwords or secrets.
