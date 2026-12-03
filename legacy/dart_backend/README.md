# Archived Dart backend

This Dart Frog API is retained for historical reference and is not used by
the current TutorMatch application. The active client and API are in
`../../frontend` and `../../backend`.

PostgreSQL setup and migrations now live in `../../database`. The compatibility
exports in `lib/db.dart` and `lib/migration_runner.dart` keep older source
references resolvable; new work should use the database package directly.
