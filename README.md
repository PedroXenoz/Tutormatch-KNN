# TutorMatch A.I.

TutorMatch is a tutor-student matching application. The active stack is the
Flutter client in [`app/`](app/), a Python Flask API in
[`backend_flask/`](backend_flask/), and PostgreSQL.

The original Dart backend in [`backend/`](backend/) and source materials in
[`reference/`](reference/) are retained as references. The PostgreSQL schema
in `backend/migrations` is authoritative and is not changed by the Flask port.

## How to run the full system

Run the database, Flask API, and Flutter app in that order. Keep the database
and API running while using the app.

### Install the prerequisites

- **Database:** PostgreSQL 18 or newer. pgAdmin is optional; the setup guide
  also uses the PostgreSQL command-line tools.
- **API:** Python 3.11 or newer.
- **Flutter app:** Flutter SDK, which includes Dart. Install Chrome to run the
  web app, or Android Studio and the Android SDK to use an Android emulator.
- **Editor:** Visual Studio Code is recommended.

### Open the project in VS Code

Open the repository folder in VS Code from PowerShell:

```powershell
code C:\Users\pedro\Documents\tutormatch_ai
```

In VS Code, open an integrated terminal with **Terminal > New Terminal**
(`Ctrl+Shift+backtick`). Use a separate terminal for each service so the database,
API, and app can stay running at the same time. The commands below assume the
repository is at `C:\Users\pedro\Documents\tutormatch_ai`; adjust the path if
you keep it elsewhere.

### 1. PostgreSQL database

1. Install PostgreSQL if needed and make sure its local server is running.
2. Create the `tutormatch` and `tutormatch_test` databases and the
   `tutormatch_app` role, then apply the existing schema migrations.
   Follow the [PostgreSQL setup and migration guide](backend/README.md), which
   uses [`backend/scripts/setup_postgres.sql`](backend/scripts/setup_postgres.sql)
   and the authoritative migrations in `backend/migrations`.
3. After configuring the migration credentials described in that guide, run
   the migration command from a VS Code terminal:

   ```powershell
   Set-Location C:\Users\pedro\Documents\tutormatch_ai\backend
   dart run bin\migrate.dart
   ```

   To initialize the test database too, run
   `dart run bin\migrate.dart --db tutormatch_test`. These Dart commands only
   apply the schema; do not start the Dart backend. The running API is Flask.

Keep database passwords in local configuration only. Do not put them in this
README, Flutter settings, or chat.

### 2. Flask API

In a new VS Code terminal, install the Python dependencies and create the
local configuration file (do this once):

```powershell
Set-Location C:\Users\pedro\Documents\tutormatch_ai\backend_flask
py -m venv .venv
.\.venv\Scripts\Activate.ps1
py -m pip install -r requirements.txt
Copy-Item .env.example .env
```

Open `backend_flask\.env` in VS Code and set `DB_PASSWORD` for the
`tutormatch_app` PostgreSQL role. Keep `DB_NAME=tutormatch`. Set unique local
values for `JWT_SECRET` and `OTP_PEPPER`; the `.env.example` file explains
how. Do not share or commit `.env`.

To enable login reCAPTCHA v2 on Web and Android, set both
`RECAPTCHA_SITE_KEY` and `RECAPTCHA_SECRET_KEY` in `backend_flask\.env`.
Configure the Google key for the `localhost` domain. The site key may be
public, but keep the secret only in the Flask environment. If both are blank,
the app clearly indicates that verification is disabled while server-side
login rate limits and lockouts remain active.

Start the API in that terminal:

```powershell
py app.py
```

The API listens on port `8080`. Check it from another terminal:

```powershell
curl.exe http://127.0.0.1:8080/health
```

A healthy response is `{"ok":true}`. For the full API setup, email behavior,
and test instructions, see the [Flask API guide](backend_flask/README.md).

### 3. Flutter app

In another VS Code terminal:

```powershell
Set-Location C:\Users\pedro\Documents\tutormatch_ai\app
flutter pub get
```

Run in Chrome:

```powershell
flutter run -d chrome --web-port 80
```

Port 80 keeps the browser origin at `http://localhost`, which the API allows
through CORS. Make sure that port is free. Or, with an Android emulator
already running:

```powershell
flutter devices
flutter run -d emulator-5554
```

Use the device ID shown by `flutter devices` if it differs. The browser build
uses `http://localhost:8080`; the Android emulator build uses
`http://10.0.2.2:8080` to reach the API on the host computer. The Flutter app
does not need database credentials. Keep PostgreSQL and the Flask API running
while using it.

### Optional: load demo accounts

After the database migrations are applied, run this from a separate terminal
to create or reset the fictional demo accounts:

```powershell
Set-Location C:\Users\pedro\Documents\tutormatch_ai\backend_flask
py seed_demo.py --reset
```

The demo password is `demo1234`. The `@example.test` addresses cannot receive
email; development OTP messages are available in the Flask outbox.

## Project status

Phase-by-phase migration progress and verification results are tracked in
[`FLASK_PORT_PLAN.md`](FLASK_PORT_PLAN.md). Do not copy secrets into this
README, the Flutter app, or source control.
