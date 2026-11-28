# Starting TutorMatch and Demo Accounts

TutorMatch runs as two parts: a Dart Frog backend on the Windows PC and an
Android Flutter app on the emulator. PostgreSQL and the backend stay on the PC;
the emulator connects to the backend at `10.0.2.2`.

For first-time PostgreSQL setup, environment configuration, migrations, and
troubleshooting, see the root [README.md](./README.md).

## Start the backend

1. Make sure the local PostgreSQL service is running and the `tutormatch`
   database has been created and migrated.
2. Ensure `backend\.env` is configured locally with the runtime database
   settings. Do not copy passwords or secrets into this document.
3. In a PowerShell window, start the backend:

   ```powershell
   cd C:\Users\John Russel\Desktop\TutorMatch_Flutter\backend
   dart_frog dev --hostname 0.0.0.0 --port 8080
   ```

4. In another PowerShell window, check that it is responding:

   ```powershell
   curl.exe http://127.0.0.1:8080/health
   ```

## Start the Android app

1. Start the Android emulator from Android Studio Device Manager. The configured
   emulator is `emulator-5554`.
2. In a separate PowerShell window, run:

   ```powershell
   cd C:\Users\John Russel\Desktop\TutorMatch_Flutter\app
   flutter run -d emulator-5554 --dart-define=API_BASE_URL=http://10.0.2.2:8080
   ```

   If the emulator has a different device ID, check it with `flutter devices`
   and substitute that ID. A physical Android device must use the PC's
   reachable LAN IP instead of `10.0.2.2`.

## Seed demo accounts

From `backend`, run the seeder once migrations are applied:

```powershell
cd C:\Users\John Russel\Desktop\TutorMatch_Flutter\backend
dart run bin\seed_demo.dart
```

The seeder is idempotent. It creates or updates the eight fictional accounts
below from the reference seed fixture. All eight are email-verified and use
the password `demo1234`.

| Name | Role | Email |
|---|---|---|
| Maria Santos | Tutor | `maria@example.test` |
| John Paul Reyes | Tutor | `johnpaul@example.test` |
| Angelica Dumanhog | Tutor | `angelica@example.test` |
| Kevin Lumactod | Tutor | `kevin@example.test` |
| Ana Mae Cabahug | Student | `ana@example.test` |
| Mark Joseph Orquia | Student | `mark@example.test` |
| Shaira Mae Bautista | Student | `shaira@example.test` |
| Reymart Salazar | Student | `reymart@example.test` |

Use Ana to test the student experience and Maria to test the tutor experience.

### Other test accounts

`test1@example.test` is a manually registered test account from earlier API
checks; it is not created by the demo seeder, and its password may have changed.
The seeder's `--reset` option preserves this address while resetting other
`@example.test` accounts.

Accounts registered through the app's sign-up flow are separate from these
seeded demo accounts.
