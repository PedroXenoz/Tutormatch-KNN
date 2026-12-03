# TutorMatch

TutorMatch is organized by system responsibility:

| Folder | Responsibility |
|---|---|
| [`frontend/`](frontend/) | Flutter web and mobile client |
| [`backend/`](backend/) | Active Python Flask API |
| [`database/`](database/) | PostgreSQL setup, migrations, and migration runner |
| [`machine_learning/`](machine_learning/) | Offline KNN ranking and evaluation |
| [`legacy/`](legacy/) | Archived Dart API and unused shared Dart package |
| [`docs/`](docs/) | Setup guides, component documentation, and historical plans |

The Flutter client calls the Flask API; the API connects to PostgreSQL. The
KNN package is currently for offline evaluation and is not a separate runtime
service. The archived Dart API is not used by the active application.

## Local setup

Use separate terminals for the database setup, API, and Flutter app. Detailed
instructions are in [`docs/setup/RUN_SYSTEM.md`](docs/setup/RUN_SYSTEM.md).

1. Prepare PostgreSQL and apply the migrations from `database/`.
2. Configure `backend/.env`, install `backend/requirements.txt`, and run the
   Flask API.
3. Install Flutter dependencies from `frontend/` and run the client.

The active API listens on port `8080`. Keep secrets in local `.env` files;
never commit them.

## Verification

Run these commands from the repository root:

```powershell
py -m pytest backend\tests machine_learning\tests
Set-Location frontend
flutter analyze
flutter test
```

Database-backed tests use `tutormatch_test`, not the runtime database.

## Deployment note

Folder paths changed during the project reorganization. Update any hosting
service root directories and build/start commands to point at `backend/` or
`frontend/`, as appropriate. For Render API photo persistence, mount a disk
and set `UPLOADS_DIR` to its mount path.
