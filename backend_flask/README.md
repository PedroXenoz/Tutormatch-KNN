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
API. The Flask service does not create or alter the schema. Apply migrations with a
database role that owns the schema; the runtime `tutormatch_app` role is not a
schema owner.

The admin dashboard adds an additive migration at
`backend_flask/migrations/003_admin_dashboard.sql`. Apply it to both
`tutormatch` and `tutormatch_test` after the existing migrations; it creates
the verification and audit tables and adds report-resolution fields. The
reference Dart backend and its migrations remain unchanged.

From `backend_flask`, apply it as the schema owner (enter credentials through
the database prompt or your approved local credential mechanism; do not put a
password in the command):

```powershell
psql -h 127.0.0.1 -p 5432 -U SCHEMA_OWNER -d tutormatch -v ON_ERROR_STOP=1 -f .\migrations\003_admin_dashboard.sql
psql -h 127.0.0.1 -p 5432 -U SCHEMA_OWNER -d tutormatch_test -v ON_ERROR_STOP=1 -f .\migrations\003_admin_dashboard.sql
```

Tutor evidence files are stored privately under
`backend_flask/private_verification` by default, outside public uploads. Set
`VERIFICATION_STORAGE_DIR` in the local environment to use a different
private directory. Only admin-authorized evidence downloads are exposed by
the API.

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

CORS allows local origins at the default port and port 8081, with bearer
authorization and JSON content headers. Cookie credentials are not enabled.
For a separately hosted Flutter web app, set `CORS_ALLOWED_ORIGINS` to its
exact HTTPS origin (multiple origins may be comma-separated). Build the web
app with `--dart-define=API_BASE_URL=https://<your-api-host>`.

## Profile input limits

Profile photos accept JPG, PNG, or WebP files up to 10 MiB. Location choices
are limited to Cabadbaran City, Agusan del Norte and the barangays supported by
distance matching: Del Pilar, Calibunan, Comagascas, Katugasan, Concepcion,
San Agustin, San Jose, Mabini, La Union, Sanghan, Marang, Tagmamarkay,
Tagongtong, and Tubo-Tubo. The API validates these choices for registration
and profile updates.

Profile photos are stored under `backend_flask/uploads` by default. Render's
service filesystem is ephemeral, so attach a persistent disk (for example
mounted at `/var/data`) and set `UPLOADS_DIR=/var/data/uploads` in the API
service environment to keep uploaded photos across deploys and restarts.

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
