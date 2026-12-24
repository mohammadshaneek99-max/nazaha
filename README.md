# Nazaha

Exam integrity for paper exams at universities. Students check in with their own phone at the hall door, the phone
stays in exam mode until the exam ends, and the proctor sees every student's status live. The university gets a record
of each session.

The app and the panel are in Arabic. The first university is the Hashemite University, Jordan.

## Parts

| Part | Stack | Location |
| --- | --- | --- |
| Mobile app for students and proctors | Flutter, with Kotlin and Swift | `app/` |
| Backend | Postgres functions on Supabase | `supabase/migrations/` |
| Microsoft sign-in | Supabase Edge Function (Deno) | `supabase/functions/nz-microsoft-login/` |
| University and owner panel | One static page | `docs/admin/` (`admin` is a symlink to it) |
| Record verification and privacy policy | Static pages | `docs/verify.html`, `docs/privacy.html` |
| Store listings (Arabic) | | `store/` |

[ARCHITECTURE.md](ARCHITECTURE.md) explains how the parts work together, [docs/SETUP.md](docs/SETUP.md) covers setup in
detail (Arabic), and [PROGRESS.md](PROGRESS.md) tracks open work (Arabic).

## Run the app

Needs Flutter 3.29 or newer, Python 3, and Android Studio or Xcode 26 or newer. The platform projects are generated and only the
hand-written native files are committed, so generate them once:

```bash
cd app
flutter create --org jo --project-name nazaha --platforms android,ios .
flutter pub get
python3 tool/setup_native.py
dart run flutter_launcher_icons
flutter run
```

For iOS, run `pod install` in `app/ios` and then `tool/setup_native.py` again. Bluetooth, the camera and exam mode need a
real phone.

The panel needs no build. Serve `docs/` and open `/admin/`:

```bash
python3 -m http.server 8000 --directory docs
```

## Configuration

Defaults are in `app/lib/config.dart` and can be overridden with `--dart-define`:

| Key | Meaning |
| --- | --- |
| `NZ_INSTITUTION` | Default university code; `demo` builds the trial version |
| `NZ_SUPABASE_URL`, `NZ_SUPABASE_KEY` | Backend address and publishable key |
| `NZ_MS_CLIENT_ID`, `NZ_MS_TENANT`, `NZ_MS_REDIRECT` | Microsoft Entra application |
| `NZ_PRIVACY_URL` | Privacy policy |

The Edge Function reads `NZ_MS_CLIENT_ID` from its environment. The CI secrets are `SHOREBIRD_TOKEN`, `ASC_KEY_P8` and the
optional `IOS_*` signing secrets listed in `ios-ipa.yml`. No secret belongs in this repository.

## Test

```bash
cd app
flutter analyze lib test
flutter test $(ls test/*_test.dart | grep -v screens_test)
flutter test --update-goldens test/screens_test.dart   # writes app/screenshots
```

The database checks need a scratch database with the current schema and the `demo` institution. Each one rolls back its
own data, prints nothing when it passes and fails with the name of the broken step:

```bash
for f in supabase/tests/*.sql; do psql "$DATABASE_URL" -X -q -v ON_ERROR_STOP=1 -f "$f"; done
```

## Release

Order: database migrations, Edge Function, web pages, then the app. GitHub Actions builds the app; the workflows are
listed in [ARCHITECTURE.md](ARCHITECTURE.md#build-and-release). A push to `main` that touches `app/` uploads a TestFlight build; everything else is started by hand.

## Backup and restore

The Supabase free plan keeps no backups. `Actions > Backup > Run workflow` dumps the `nazaha` and `public`
schemas with `supabase/tool/backup.sh`, encrypts the dump (AES-256) and keeps it for 90 days as a run artifact.
It needs two repository secrets: `SUPABASE_DB_URL` (the Session pooler connection string) and `BACKUP_PASSPHRASE`.
The passphrase is the only way to open a backup; keep a copy outside GitHub.

To restore into a database that already has the Supabase roles and the `extensions` schema:

```sh
gpg --output db.dump --decrypt nazaha-<date>-<label>.dump.gpg
pg_restore --no-owner --clean --if-exists --dbname "$DB_URL" db.dump
```

## Status

Beta on TestFlight; not yet in the App Store or Google Play. See [PROGRESS.md](PROGRESS.md).
