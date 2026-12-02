# Run the TutorMatch Website

The website needs PostgreSQL, the Flask API, and the Flutter web app. Use
PowerShell and start them in this order. This does not start the mobile app.

## 1. Start PostgreSQL

Check whether the PostgreSQL service is running:

```powershell
Get-Service *postgres*
```

If it is stopped, start it using the service name shown:

```powershell
Start-Service -Name "<service-name>"
```

## 2. Apply database migrations if needed

Run migrations for a new database or after schema changes. For first-time
database and migration-credential setup, see the
[PostgreSQL guide](./backend/README.md).

```powershell
Set-Location C:\Users\pedro\Documents\tutormatch_ai\backend
dart run bin\migrate.dart
```

## 3. Start the Flask API

The API needs the local `backend_flask\.env` configuration file. If the
Python virtual environment does not exist yet, create it and install the
dependencies:

```powershell
Set-Location C:\Users\pedro\Documents\tutormatch_ai\backend_flask
py -m venv .venv
.\.venv\Scripts\python.exe -m pip install -r requirements.txt
```

In the first PowerShell terminal:

```powershell
Set-Location C:\Users\pedro\Documents\tutormatch_ai\backend_flask
.\.venv\Scripts\python.exe app.py
```

Check that the API is ready from another terminal:

```powershell
curl.exe http://127.0.0.1:8080/health
```

The healthy response is `{"ok":true}`.

## 4. Start the website

In a second PowerShell terminal:

```powershell
Set-Location C:\Users\pedro\Documents\tutormatch_ai\app
flutter pub get
flutter run -d chrome --web-port 80
```

Open `http://localhost` in Chrome. Keep PostgreSQL and the API running while
using the website. Port 80 must be free.

Press `Ctrl+C` in the API and Flutter terminals to stop them.
