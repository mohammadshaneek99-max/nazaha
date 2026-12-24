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
flutter run --flavor full
```

Android has two flavors: `play` only monitors, like the iPhone app, and is the build for Google Play; `full` adds the
optional lock for a build a university distributes itself. iOS takes no `--flavor`.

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

## Tests

```bash
(cd app && flutter analyze lib test && flutter test $(ls test/*_test.dart | grep -v screens_test))
(cd app && flutter test --update-goldens test/screens_test.dart)    # writes app/screenshots
tool/test-db.sh                                                     # migrations, SQL checks, rollbacks
node --experimental-strip-types --test 'supabase/functions/**/*.test.ts'
python3 tool/panel-e2e/run.py --shots /tmp/panel                    # the panel in headless Chromium
```

The last three need Node 22; the database and panel runs also need Postgres 16 or newer (`PGHOST`, `PGPORT`, `PGUSER`),
and the panel run `pip install -r tool/panel-e2e/requirements.txt`. Both build a scratch database from the migration
files and drop it; `supabase/tests/bootstrap.sql` lists what the files alone do not create. GitHub runs the three on
every change to `supabase/`, `docs/admin/` or the tools.

## Release

Order: database migrations, Edge Function, web pages, then the app. GitHub Actions builds the app; the workflows are
listed in [ARCHITECTURE.md](ARCHITECTURE.md#build-and-release). A push to `main` that touches `app/` uploads a TestFlight build; everything else is started by hand.

## Status

Beta on TestFlight; not yet in the App Store or Google Play. See [PROGRESS.md](PROGRESS.md).
