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

## Tutor recommendations

Student searches for tutors use scikit-learn's `NearestNeighbors` over
eligible tutor profiles loaded from PostgreSQL. `tutor_knn.py` one-hot encodes
format, subject, style, goal, and availability categories, then standardizes
the five student-to-tutor match scores before fitting and querying the model.
The existing match score, band, reasons, and filters remain available.

The response includes `ranking.fittedTutorCount`, `ranking.featureCount`, and
each result's `match.knnDistance` as evidence of the fit and nearest-neighbor
calculation. Tutor searches for students and offline label evaluation keep
their existing weighted ranking.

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

The repository root `render.yaml` defines a free Render web service for this
API and a static site for Flutter Web. Set the Blueprint's `DATABASE_URL` to
Neon's pooled connection string for the restricted `tutormatch_app` role.
The string must include `sslmode=require`.

Set `CORS_ALLOWED_ORIGINS` and `APP_BASE_URL` to the deployed Flutter site's
HTTPS origin. Set the static site's `API_BASE_URL` to the API's HTTPS URL.
`APP_BASE_URL` is used for password-reset links. Set these values in Render
before the first deploy so the API health check can reach Neon and the web
build can find the API.

The free Render API service can sleep while idle, so the first request after
inactivity may take longer. Its filesystem is temporary: profile photos,
tutor verification files, and report photos can be lost when the service
restarts or redeploys. The free Blueprint does not attach a persistent disk. A
paid Render service and disk are needed for always-on API service and durable
local uploads. Neon may also suspend an idle free compute, which can add delay
to the first database request after inactivity.

For email verification and password resets, the Blueprint starts with
`MAIL_DEV_MODE=true`; this writes messages to the service logs instead of
sending them. Configure an SMTP provider and set `MAIL_DEV_MODE=false` before
opening registration to real users. Configure both reCAPTCHA keys in Render
if you want login CAPTCHA enabled.

To build a mobile APK that talks to the deployed API, pass its HTTPS URL as
`API_BASE_URL`; see `../frontend/README.md` for the command.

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
