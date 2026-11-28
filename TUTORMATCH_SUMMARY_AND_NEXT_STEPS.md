# TutorMatch: Flutter/Dart + PostgreSQL conversion

Summary written 28 Nov 2026. Project folder: `C:\Users\John Russel\Desktop\TutorMatch_Flutter`

---

## 1. What this project is

The original TutorMatch (Flask + MySQL + vanilla JS) has been converted into:

| Part | Technology | Folder |
|---|---|---|
| Backend API | Dart Frog + `postgres` v3 (no ORM, parameterized SQL only) | `backend/` |
| Mobile/web app | Flutter (Riverpod, go_router, dio, flutter_secure_storage, image_picker) | `app/` |
| Shared models | Dart package | `shared/` |
| Database | PostgreSQL 18.6 (local install, no Docker) | databases `tutormatch`, `tutormatch_test` |
| Old project (read-only) | Flask reference | `reference/TutorMatch_Referrence-master/` |
| Plan and decisions | | `MIGRATION_PLAN.md` |

The app talks to the backend over HTTP only. It never connects to PostgreSQL directly and holds no secrets.

---

## 2. Current status

| Area | Status |
|---|---|
| Database schema (19 tables, 16 seeded subjects) | Done and verified |
| Auth: signup, OTP, login, JWT, refresh rotation, reset by security questions | Done and tested |
| Profiles, onboarding, availability, avatar upload | Done and tested |
| Search and scoring engine | Done; evaluation matches the original docs |
| Requests, chat, notifications | Done and tested |
| Sessions, reports, blocks, analytics | Done and tested |
| Flutter app (auth, onboarding, search, requests, chat, sessions, safety) | Built; analyzer clean |
| Sign-out | Added (top-right menu on every tab, plus a button on My Profile) |
| Chrome (web) support + CORS | Added; Chrome crashes/hangs are still being debugged (see section 8) |
| Brevo email OTP | Not configured yet (dev mode prints the code instead) |
| Full two-account test (student + tutor) | Not completed yet |
| Git repository | Not initialized yet |

Tests: **74 backend tests pass** (`dart test`), `flutter analyze` is clean, and the Flutter app has no widget tests.

---

## 3. Key decisions (recorded in MIGRATION_PLAN.md)

1. No reCAPTCHA. Lockout tiers plus IP/account rate limiting instead (mention the tradeoff in your paper).
2. Passwords hashed with scrypt (about 350 ms per hash).
3. Access token 15 minutes. Refresh token 30 days, rotating, hashed in the database, with reuse detection that revokes the whole token family.
4. Numeric IDs in JSON.
5. Search keeps the source's automatic distance relaxation (fewer than 3 results) with a visible `relaxedFilters` notice.
6. Excluded from V1: saved profiles, reviews, tutor verification, calls, chat attachments.
7. No account deletion.
8. Report-and-block is atomic.
9. Chat polls every 5 seconds, only while the chat screen is open.
10. Decline and cancel stay allowed while a pair is blocked.
11. Flask behavior wins where it conflicts with the docs, except password confirmation is required.
12. Intentional deviation: availability slots that partially overlap are rejected on save (the original allowed them).

---

## 4. Business rules implemented

- **Roles:** student or tutor, chosen at signup. Admin cannot be created through signup.
- **Signup:** 3 steps (account, about you, recovery with 3 different security questions), saved in one transaction.
- **OTP:** 6 digits, valid 5 minutes, 5 attempts, stored as an HMAC-SHA256 digest. Resend waits 60 seconds, with an IP cap of 5 per 10 minutes. Responses never reveal whether an account exists.
- **Login lockout:** 3 / 6 / 9 / 12 failures lock for 15 s / 30 s / 60 s / 15 min (HTTP 423).
- **Requests:** student to tutor only, 5 per day, 7-day expiry, one pending request per pair in either direction (enforced by a database index).
- **Chat:** a conversation exists only after a request is accepted. 30 messages per minute. Unread counts and read markers.
- **Sessions:** propose, accept, decline, reschedule, cancel, complete, with role rules.
- **Blocks:** hide the pair from search, lock the shared chat, cancel pending requests, pause session actions.
- **Search:** explicit only (nothing shows until you press Search). Hard filters, then weighted scoring. Barangay-level location only.

Evaluation (matches `docs/04-evaluation.md`): weighted ranking P@1 = 1.0, P@3 = 0.3703, P@5 = 0.2222, MRR = 1.0. The popularity and random baselines depend on live data and the random seed, so quote only the weighted and subject-only rows as exact.

---

## 5. Demo accounts

All demo emails end in `@example.test`, password `demo1234`.

| Role | Accounts |
|---|---|
| Tutors | maria, johnpaul, angelica, kevin |
| Students | ana, mark, shaira, reymart |
| Extra test account | `test1@example.test` / `testpass123` (student, verified; not deleted by the seeder's `--reset`) |

Leftover test data in the real database:
- Ana and Maria have a conversation, one completed session and an open report.
- **Mark has a pending request to John Paul (Physics).** For a communication test, John Paul can simply accept it. For a clean slate run `dart run bin\seed_demo.dart --reset` from `backend` and then `dart run bin\seed_demo.dart`.

---

## 6. How to run everything (Windows, Command Prompt)

Run each command on its own line. Start the backend first and leave its window open.

### Backend

```
cd /d "C:\Users\John Russel\Desktop\TutorMatch_Flutter\backend"
dart_frog dev --hostname 0.0.0.0 --port 8080 --dart-vm-service-port 8191
```

Check it from a second window: `curl.exe http://127.0.0.1:8080/health` should return `{"status":"ok",...}`.

### Android emulator

Easiest: Android Studio, Device Manager, press the play button next to `Medium Phone API 37.0`. Or:

```
"C:\Users\John Russel\AppData\Local\Android\Sdk\emulator\emulator.exe" -avd Medium_Phone_API_37.0 -gpu swiftshader_indirect
```

Do not use `C:\Android\Sdk\emulator\emulator.exe`; it gave "This app can't run on your PC". Then:

```
cd /d "C:\Users\John Russel\Desktop\TutorMatch_Flutter\app"
flutter devices
flutter run -d emulator-5554
```

The emulator reaches the backend at `http://10.0.2.2:8080` (set automatically on Android).

### Chrome (web)

```
cd /d "C:\Users\John Russel\Desktop\TutorMatch_Flutter\app"
flutter run -d chrome --web-port 5000
```

Web uses `http://localhost:8080`. Always run Flutter commands from the `app` folder, not the repository root.

### Database and tests

```
cd /d "C:\Users\John Russel\Desktop\TutorMatch_Flutter\backend"
dart run bin\migrate.dart
dart run bin\seed_demo.dart
dart test
```

Migrations use the `postgres` account (`MIGRATE_DB_USER` / `MIGRATE_DB_PASSWORD` in `backend\.env`). The running backend and tests use the limited `tutormatch_app` role.

---

## 7. What happens when you create an account

1. Fill the 3 signup steps in the app (account, about you, recovery questions). Pressing **Create account** sends one request to `POST /api/auth/register`.
2. The backend saves the user, profile, availability and hashed recovery answers in one transaction and creates a 6-digit code.
3. The app moves to the **verify email** screen.
4. The code is delivered one of two ways:
   - **Dev mode (`MAIL_DEV_MODE=true`):** printed in the backend window and appended to `backend\outbox.log`. Read it with `type outbox.log` (newest entry at the bottom).
   - **Real email (`MAIL_DEV_MODE=false` plus Brevo settings in `backend\.env`):** sent to the address you typed.
5. Enter the code. The backend marks the email verified and returns tokens.
6. The app continues to **onboarding**, where you fill in the profile (subjects, availability, budget or rate, style, goals). Then the main app opens.

The error **"Cannot reach TutorMatch. Check your connection and try again."** at Create account means the request never got a response. See section 8.

---

## 8. Known problems and fixes

| Symptom | Cause | Fix |
|---|---|---|
| `dart_frog dev` says "Expected to find a pubspec.yaml" | Wrong folder | `cd` into `backend` first (separate command) |
| `flutter run` says "No pubspec.yaml file found" | Run from the repo root | `cd app` first |
| Dart Frog: "Failed to create server socket 8181" | A leftover dart process holds the debug port | Use `--dart-vm-service-port 8191`, or `taskkill /F /IM dart.exe` |
| **"Cannot reach TutorMatch" in Chrome** (login or Create account) | Backend not running, backend not restarted after the CORS change, or the app pointing at `10.0.2.2` | 1) `curl.exe http://127.0.0.1:8080/health` must work. 2) Restart the backend. 3) Test CORS: `curl.exe -i -X OPTIONS http://localhost:8080/api/auth/login -H "Origin: http://localhost:5000" -H "Access-Control-Request-Method: POST"` should return 204 with `access-control-allow-origin`. 4) In Chrome press F12, open Console and read the red error. 5) If signup hangs only at Create account, the backend may be waiting on email: set `MAIL_DEV_MODE=true` in `backend\.env` and restart. |
| Chrome crashes at startup: `RethrownDartError: OperationError` | Stale encrypted data in browser storage (flutter_secure_storage on web) | Run on a new port (`--web-port 5001`), or delete `app\.dart_tool\chrome-device`. Permanent fix: see the Copilot prompt in section 10. |
| Chrome keeps loading, then login stops working | Same web storage problem, or the backend stopped | Same fixes as above |
| Emulator: "This app can't run on your PC" or "Access is denied" | The `C:\Android\Sdk\emulator\emulator.exe` copy is broken | Use Android Studio's play button, or the other SDK path above |
| Emulator: "Running multiple emulators with the same AVD" | Leftover crashed process or lock file | `taskkill /F /IM qemu-system-x86_64.exe`, then start again |
| Emulator crashes on start | API 37 image is unstable | Create a Pixel 7 on API 35 in Device Manager |
| `adb` not recognized | Not on PATH | Use the full path `C:\Users\John Russel\AppData\Local\Android\Sdk\platform-tools\adb.exe` |
| Migration error "relation users already exists" | Old tables from an earlier attempt | Drop and recreate the `tutormatch` database, then migrate |
| Database error "Server does not support SSL" | Local Postgres has SSL off | `DB_SSLMODE=disable` in `backend\.env` (already set) |

Windows desktop (`flutter run -d windows`) is not set up and needs Visual Studio with the C++ workload. It is not required.

---

## 9. What to do next (in order)

1. **Get the backend running and prove it:** `curl.exe http://127.0.0.1:8080/health`.
2. **Fix Chrome signup/login** using the steps in section 8. Press F12, open Console, and note the exact error.
3. **Rotate the Brevo SMTP key.** It was pasted in a chat, so treat it as exposed: delete it in Brevo (SMTP & API, SMTP keys) and create a new one. Put the new key only in `backend\.env`, never in chat or Git.
4. **Set up real email OTP** in `backend\.env`:
   ```
   MAIL_DEV_MODE=false
   MAIL_SERVER=smtp-relay.brevo.com
   MAIL_PORT=587
   MAIL_USE_TLS=true
   MAIL_USE_SSL=false
   MAIL_USERNAME=<your Brevo SMTP login, ends in @smtp-brevo.com>
   MAIL_PASSWORD=<your NEW Brevo SMTP key>
   MAIL_DEFAULT_SENDER=tutormatchai@gmail.com
   ```
   Restart the backend. Check that `tutormatchai@gmail.com` is a verified sender in Brevo. If email fails, go back to `MAIL_DEV_MODE=true`.
5. **Run the two-account communication test** (Chrome plus emulator, or two Chrome windows: one normal and one Incognito):
   - Student (Mark) in one window, tutor (John Paul) in the other.
   - Mark already has a pending request to John Paul, so John Paul can accept it from Requests. Then both open the chat and send messages; each should appear on the other side within about 5 seconds.
   - Mark proposes a session, John Paul accepts it, and then complete it.
   - Try report and block, then unblock.
6. **Create a brand-new account** through the app and verify it with the OTP.
7. **Initialize Git** in `TutorMatch_Flutter` (`git init`), check that `git status` does not list `.env` or `backend/uploads`, then commit and push to your GitHub repository.
8. **Before any demo on someone else's device or a public network:** change or remove the `demo1234` accounts and the `test1@example.test` account, and use HTTPS if it is ever hosted (release builds do not allow cleartext HTTP).
9. **For your paper:** use the decisions (section 3), business rules (section 4), the evaluation table, the deviations list in `MIGRATION_PLAN.md`, and the known gaps below.

### Known gaps versus the original

- No reCAPTCHA (lockout and rate limiting replace it).
- Notifications are in-app only (no push).
- No calls, chat attachments, saved profiles, reviews or tutor verification.
- Password-reset links in dev mode come from the backend console or `outbox.log`.
- No automated Flutter tests (only `flutter analyze`).

---

## 10. Copilot prompts to reuse when needed

### Make the web app survive bad browser storage

```
On Chrome (web) the app crashes at startup with "RethrownDartError: OperationError" from flutter_secure_storage, caused by stale or undecryptable stored data. Fix it in /app only:
1. Wrap every token read and write in token_storage.dart in try/catch. On any storage exception (including OperationError), delete all stored auth data (deleteAll), treat the user as signed out, and continue to the login screen instead of crashing.
2. Make sure the auth bootstrap in main/auth_controller handles this error path and always sets initialized = true.
3. Note in the README that browser storage is weaker than Android's.
4. Run flutter analyze and flutter build web. Do not start, stop, or taskkill the backend or the emulator.
Report briefly. Change nothing else.
```

### Diagnose "Cannot reach TutorMatch" on signup or login

```
In Chrome the app shows "Cannot reach TutorMatch. Check your connection and try again." at Create account and at login. Investigate in /app and /backend without starting, stopping, or taskkilling the backend or the emulator:
1. Show which base URL the web build uses (api_client.dart) and confirm it is http://localhost:8080 on web.
2. Make the error handling distinguish a network failure, a CORS failure, a timeout, and a server error, and show a specific message for each.
3. Check whether POST /api/auth/register can hang when MAIL_DEV_MODE=false (SMTP unreachable or slow). If it can, add a send timeout (about 10 seconds) so signup returns, logs the failure, and still lets the user use "Resend code".
4. Add a test for the timeout behavior. Run dart analyze, dart test and flutter analyze.
Report briefly.
```

---

## 11. Security reminders

- Never paste passwords, SMTP keys, JWT secrets or `backend\.env` contents into chats, screenshots or Git.
- `backend\.env` holds the database passwords, `JWT_SECRET`, `OTP_PEPPER` and the mail credentials. It is gitignored. Keep a private backup of the values you cannot regenerate (the `postgres` and `tutormatch_app` passwords).
- If you forget the `postgres` password, reset it with pgAdmin (`ALTER USER postgres PASSWORD '...';`). Your local server currently accepts local connections without checking it.
