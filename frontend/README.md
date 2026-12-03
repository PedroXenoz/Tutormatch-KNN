# TutorMatch Flutter app

The app supports Android and Flutter Web. The repository root `render.yaml`
deploys the web client and Flask API to Render.

## Build the web client locally

```powershell
Set-Location .\frontend
flutter pub get
flutter build web --release `
  --dart-define=API_BASE_URL=https://YOUR_RENDER_API_HOST
```

## Build an Android APK for the hosted API

The Android manifest already includes Internet permission. Build with the
Render API URL so the APK calls the online backend rather than the local
emulator address:

```powershell
Set-Location .\frontend
flutter build apk --release `
  --dart-define=API_BASE_URL=https://YOUR_RENDER_API_HOST
```

The APK is written to
`build\app\outputs\flutter-apk\app-release.apk`. Rebuild it whenever the API
URL changes.

See the [repository README](../README.md), [backend README](../backend/README.md),
and [database README](../database/README.md) for hosting and Neon setup.
