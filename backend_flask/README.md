# TutorMatch Flask API

The active stack is the existing Flutter app, this Python Flask API, and
PostgreSQL. `/backend` remains the Dart backend reference; the schema in
`/backend/migrations` remains authoritative and must not be changed for this
port.

## Requirements

- Python 3.11 or newer
- PostgreSQL with `tutormatch` and `tutormatch_test` databases
- The `tutormatch_app` runtime role

Apply the existing PostgreSQL migrations to both databases before running the
API. The Flask service does not create or alter the schema.

## Configure and install

From the repository root in PowerShell:

```powershell
Set-Location .\backend_flask
py -m venv .venv
.\.venv\Scripts\Activate.ps1
py -m pip install -r requirements.txt
Copy-Item .env.example .env
```

Edit `backend_flask\.env` locally. Set `DB_PASSWORD` for the
`tutormatch_app` role, generate independent values for `JWT_SECRET` and
`OTP_PEPPER`, and keep `DB_NAME=tutormatch`. The example defaults to
`MAIL_DEV_MODE=true`, so OTP/reset messages are written to the development
outbox rather than requiring SMTP. Never commit `.env` or share its values.

To enable the login reCAPTCHA v2 checkbox in Flutter Web and Android, set both
`RECAPTCHA_SITE_KEY` and `RECAPTCHA_SECRET_KEY` in this file. Configure the
Google key for the `localhost` domain used by the local web app and Android
WebView. The site key is public; keep the secret only in the Flask environment.
If both values are empty, local login continues with server-side rate limits
and lockouts. A partial configuration is rejected by `/api/public-config`.

The test configuration selects `tutormatch_test`; the database role and
password still come from the local `.env`.

## Run

From `backend_flask`:

```powershell
py app.py
```

By default the API binds to `0.0.0.0:8080`. `HOST` and `PORT` can override
those settings locally. Check application and database readiness with:

```powershell
curl.exe http://127.0.0.1:8080/health
```

The endpoint returns `200 {"ok":true}` when PostgreSQL is reachable and `503
{"ok":false}` otherwise. `/api/health` remains as an alias.

CORS allows only `http://localhost` and `http://127.0.0.1`, with bearer
authorization and JSON content headers. Cookie credentials are not enabled.

## Tests

From the repository root:

```powershell
py -m pytest backend_flask\tests
```

Database-backed tests use `tutormatch_test`, never the runtime database.

## Demo accounts

After migrations are applied, optionally seed or reset the fictional
`@example.test` demo accounts:

```powershell
py seed_demo.py --reset
```

Demo password: `demo1234`. These addresses cannot receive real email; use the
development outbox when checking OTP behavior.
