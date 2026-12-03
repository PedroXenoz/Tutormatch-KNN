# Demo accounts

Follow [`RUN_SYSTEM.md`](RUN_SYSTEM.md) to start the database, API, and
Flutter client. After applying the database migrations, run the demo seeder
from the repository root in PowerShell:

```powershell
Set-Location .\backend
py seed_demo.py
```

Use `py seed_demo.py --reset` to recreate only the fictional `@example.test`
accounts. The demo password for all seeded accounts is `demo1234`.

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

These addresses cannot receive email. OTP messages are available in the
development outbox.
