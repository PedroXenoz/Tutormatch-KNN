# TutorMatch database

This folder owns the PostgreSQL setup SQL, numbered schema migrations, and
Dart migration runner. The active API is in `../backend`; the runner is a
database tool and does not run the old Dart API.

## Configure

From the repository root in PowerShell:

```powershell
Set-Location .\database
Copy-Item .env.example .env
dart pub get
```

Set `MIGRATE_DB_PASSWORD` in `database\.env` for the schema-owner account.
The runner accepts only the `tutormatch` and `tutormatch_test` databases.

## Initialize PostgreSQL

Create the databases and least-privilege runtime role with the setup script,
then apply the numbered migrations. The SQL script requires an `app_password`
psql variable; supply it using your approved local-only method. Do not put
the password in a committed file or chat.

```powershell
psql -U postgres -v app_password=YOUR_LOCAL_APP_PASSWORD -f .\scripts\setup_postgres.sql
dart run .\bin\migrate.dart
dart run .\bin\migrate.dart --db tutormatch_test
```

The runner records applied migration versions and checksums. Existing
migrations are immutable; add a new numbered SQL file for schema changes.

## Verify

```powershell
dart analyze
dart test
```

The Flask API does not create or alter the database schema.
