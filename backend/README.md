# TutorMatch Flask API

This is the active TutorMatch API. The Flutter client is in `../frontend`,
PostgreSQL setup and migrations are in `../database`, and offline ranking
experiments are in `../machine_learning`.

## Requirements

- Python 3.11 or newer
- PostgreSQL with `tutormatch` and `tutormatch_test` databases
- The `tutormatch_app` runtime role

Apply database migrations from `../database` before starting the API. The
Flask service does not create or alter the database schema.

## Configure and run

From the repository root in PowerShell:

```powershell
Set-Location .\backend
py -m venv .venv
.\.venv\Scripts\Activate.ps1
py -m pip install -r requirements.txt
Copy-Item .env.example .env
py app.py
```

Set `DB_PASSWORD`, `JWT_SECRET`, and `OTP_PEPPER` in `backend\.env`. Keep
secrets out of source control. To enable login reCAPTCHA, set both
`RECAPTCHA_SITE_KEY` and `RECAPTCHA_SECRET_KEY`. The example defaults to
development email mode; OTP and password-reset messages are written to the
local outbox.

The API listens on `0.0.0.0:8080` by default. Check readiness with:

```powershell
curl.exe http://127.0.0.1:8080/health
```

## Hosting

Configure `CORS_ALLOWED_ORIGINS` with the exact deployed web origin. For
Render, attach persistent storage and set `UPLOADS_DIR` to the mount path so
profile photos survive deploys. Build the Flutter web client with
`--dart-define=API_BASE_URL=https://<your-api-host>`.

For the API's Render service, set the Root Directory to `backend`, the build
command to `pip install -r requirements.txt`, and the start command to
`python app.py`.

## Tests and demo accounts

From the repository root:

```powershell
py -m pytest backend\tests
```

Database-backed tests target `tutormatch_test`. To seed fictional demo
accounts after migrations have run:

```powershell
Set-Location .\backend
py seed_demo.py --reset
```

The demo password is `demo1234`; the `@example.test` accounts cannot receive
email.
