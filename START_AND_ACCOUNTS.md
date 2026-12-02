# Start TutorMatch and Demo Accounts

## Start the website

Follow [RUN_SYSTEM.md](./RUN_SYSTEM.md) to start PostgreSQL, the Flask API,
and the Flutter website. This note covers optional demo-account setup.

## Create demo accounts

After the database has been migrated, run the seeder from a separate
PowerShell terminal:

```powershell
Set-Location C:\Users\pedro\Documents\tutormatch_ai\backend_flask
.\.venv\Scripts\python.exe seed_demo.py
```

The seeder creates or updates the eight fictional accounts below. The demo
password for all of them is `demo1234`.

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

Use Ana to check the student experience and Maria to check the tutor
experience. These demo accounts are email-verified, and their `@example.test`
addresses cannot receive email.

`test1@example.test` is a separate account from earlier API testing. It is not
created by the demo seeder, and its password may have changed. Accounts
registered through the website are also separate from these demo accounts.
