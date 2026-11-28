# TutorMatch

TutorMatch is an Android Flutter app backed by a Dart Frog API and PostgreSQL.
The backend and database stay on the Windows host; the Android emulator talks
to the backend over HTTP at `10.0.2.2`.

## Requirements

- Windows 11, Flutter 3.47.8 stable, Android Studio, and Android SDK 36.
- The running Android emulator `emulator-5554` (Medium_Phone_API_37.0).
- A local PostgreSQL server. The setup in this workspace has PostgreSQL 18
  installed; the app schema uses PostgreSQL-compatible SQL and the migration
  plan targets PostgreSQL 16 or newer.
- Dart Frog CLI available on `PATH`.
- No Docker is required. Do not enable or use Flutter desktop or web targets.

## 1. Create the databases and app role

From the repository root, run the setup SQL as the PostgreSQL administrator.
Supply the app-role password locally at the prompt; do not put it in this
README, source control, or the Flutter app.

```powershell
cd C:\Users\John Russel\Desktop\TutorMatch_Flutter
& "C:\Program Files\PostgreSQL\18\bin\psql.exe" `
  -U postgres `
  -v app_password="<enter the tutormatch_app password locally>" `
  -f backend\scripts\setup_postgres.sql
```

The script creates `tutormatch`, `tutormatch_test`, and the least-privilege
`tutormatch_app` role. It is safe to rerun.

## 2. Configure backend environment

Copy `backend\.env.example` to `backend\.env`. Keep the credentials in that
local, gitignored file and set the blank password values locally:

- `DB_NAME=tutormatch`, `DB_USER=tutormatch_app`,
  `DB_PASSWORD=<the app-role password>`, `DB_SSLMODE=disable` for local runtime.
- `MIGRATE_DB_USER=postgres` and `MIGRATE_DB_PASSWORD=<the PostgreSQL
  administrator password>` for migrations only.
- `TEST_DB_NAME=tutormatch_test`, `TEST_DB_USER=tutormatch_app`,
  `TEST_DB_PASSWORD=<the app-role password>`, and
  `TEST_DB_SSLMODE=disable` for tests.
- Keep `HOST=0.0.0.0` and `PORT=8080`.
- Keep the generated `JWT_SECRET`, `OTP_PEPPER`, and related secrets from your
  existing `.env`; do not copy them into the app or share them.
- `MAIL_DEV_MODE=true` prints OTP/reset information to the backend console and
  appends it to `backend\outbox.log`. SMTP is optional.

Never substitute the migration credentials for runtime or test credentials.
The migration runner restricts its `--db` option to `tutormatch` and
`tutormatch_test`.

## 3. Apply migrations

In PowerShell:

```powershell
cd C:\Users\John Russel\Desktop\TutorMatch_Flutter\backend
dart run bin\migrate.dart
```

To initialize the test database as well, run:

```powershell
dart run bin\migrate.dart --db tutormatch_test
```

The migration runner reads `MIGRATE_DB_USER` and `MIGRATE_DB_PASSWORD`.
Running either command again is safe; it reports that no migrations are
pending.

## 4. Seed demo accounts

From `backend`:

```powershell
dart run bin\seed_demo.dart
```

The seeder is idempotent and creates four tutors and four students from the
read-only reference fixture. Demo emails end in `@example.test`; the password
is `demo1234`. To reset only demo-domain accounts while preserving
`test1@example.test`:

```powershell
dart run bin\seed_demo.dart --reset
```

## 5. Run backend and tests

Start the backend in its own PowerShell window; it binds to all host
interfaces:

```powershell
cd C:\Users\John Russel\Desktop\TutorMatch_Flutter\backend
dart_frog dev --hostname 0.0.0.0 --port 8080
```

Confirm it responds from another terminal:

```powershell
curl.exe http://127.0.0.1:8080/health
```

Run backend validation from the `backend` directory:

```powershell
dart analyze
dart test
```

Plain `dart test` discovers the complete suite. Database-backed tests use
`tutormatch_test`, with `TEST_DB_USER=tutormatch_app` and the local app-role
password in `TEST_DB_PASSWORD`; they do not use `tutormatch`.

## 6. Run on the Android emulator

Keep PostgreSQL and the backend running on the PC. In a separate PowerShell
window:

```powershell
cd C:\Users\John Russel\Desktop\TutorMatch_Flutter\app
flutter analyze
flutter run -d emulator-5554 --dart-define=API_BASE_URL=http://10.0.2.2:8080
```

`API_BASE_URL` is configurable with `--dart-define`; the default is
`http://10.0.2.2:8080` for the Android emulator. A physical Android device
must use the PC's reachable LAN IP instead. The app has no database
credentials. Internet permission is present, and cleartext HTTP is allowed
only by the Android debug manifest; release builds do not enable cleartext.

## Manual app walkthrough

1. Sign in as `ana@example.test` with the demo password `demo1234`.
2. Search explicitly for a subject, inspect the match score/reasons, and open
   a profile.
3. Send a request with an introduction.
4. Sign out and sign in as a demo tutor such as `maria@example.test`.
5. Accept the request from **Requests**, open the new conversation, exchange
   messages, and mark the latest messages read.
6. Propose a session and test its accept/decline/reschedule/cancel/complete
   actions using the appropriate participant account.
7. Check **Alerts** for notifications. From profile/chat safety options, test
   report, report-and-block, unblock, and the blocked-account list.

## Current gaps versus the original

- reCAPTCHA is intentionally omitted; account lockouts and IP/account rate
  limits remain the approved capstone alternative.
- Notifications are in-app only; there is no push-delivery service.
- Voice/video calls, chat attachments, saved profiles, reviews, and tutor
  verification remain excluded from this V1 scope.
- Development password-reset tokens are delivered through the backend
  console/outbox; production SMTP delivery must be configured separately.
