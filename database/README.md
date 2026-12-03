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
Migration `005_report_evidence.sql` adds the private report-photo metadata
table used by the API; apply it with the migration runner before deploying the
report-photo feature.

## Verify

```powershell
dart analyze
dart test
```

The Flask API does not create or alter the database schema.

## Neon

Create a Neon database named `tutormatch`. In `database\.env`, copy the
database host, port, and database name from Neon's **direct** connection
details, set `DB_SSLMODE=require`, and use the Neon owner credentials for
`MIGRATE_DB_USER` and `MIGRATE_DB_PASSWORD`.

Before applying migrations, create the restricted API role and grant it
access. From the repository root, connect `psql` to the Neon database as its
owner and run this command. `psql` prompts securely for the owner and runtime
role passwords:

```powershell
psql "host=YOUR_NEON_HOST port=5432 dbname=tutormatch user=YOUR_NEON_OWNER sslmode=require" -f .\database\scripts\setup_neon.sql
```

Keep both passwords out of source control and chat. Then apply the migrations
using the Neon owner credentials in `database\.env`:

```powershell
Set-Location .\database
dart run .\bin\migrate.dart
```

For Render, set `DATABASE_URL` to Neon's pooled connection string for the
`tutormatch_app` role. Do not use the owner connection string for the running
API. The migration runner uses the separate direct owner connection.
