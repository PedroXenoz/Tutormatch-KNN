# Run TutorMatch locally

The local system uses PostgreSQL, the Flask API, and the Flutter client. Start
and stop the API and client in separate terminals.

## 1. Prepare PostgreSQL

Follow [`../../database/README.md`](../../database/README.md) to create the
databases, configure the migration tool, and apply schema migrations. Use
`tutormatch_test` for tests; do not point tests at the runtime database.

## 2. Configure and start the API

From the repository root in PowerShell:

```powershell
Set-Location .\backend
py -m venv .venv
.\.venv\Scripts\Activate.ps1
py -m pip install -r requirements.txt
Copy-Item .env.example .env
```

Set the local database password, `JWT_SECRET`, and `OTP_PEPPER` in
`backend\.env`. Keep this file private. Start the API:

```powershell
py app.py
```

Check it from another terminal:

```powershell
curl.exe http://127.0.0.1:8080/health
```

## 3. Start the Flutter client

From the repository root in another terminal:

```powershell
Set-Location .\frontend
flutter pub get
flutter run -d chrome --web-hostname localhost --web-port 3000
```

Open `http://localhost:3000`. Port 3000 must be available. The API must remain
running while using the client. For Android, start an emulator and use:

```powershell
flutter devices
flutter run -d <emulator-device-id>
```

The app uses `http://localhost:8080` on web and `http://10.0.2.2:8080` on the
Android emulator.

## Stop

Press `Ctrl+C` in the API and Flutter terminals. PostgreSQL is a separate
service and should only be stopped if you know no other local application
needs it.
