# Nazaha: architecture

Nazaha keeps students' phones out of paper exams. From check-in until the exam ends the phone stays in exam mode, and
anything that needs attention reaches the proctor in the hall within seconds.

## Components

| Part | Stack | Location |
| --- | --- | --- |
| Mobile app (student and proctor) | Flutter, Dart | `app/lib` |
| Android exam mode | Kotlin: foreground service and phone-use signals in both flavors (`src/main`); accessibility guard, on-device VPN, call screening and device admin only in the `full` flavor (`src/full`) | `app/android/app/src` |
| iOS exam mode | Swift: monitoring, Automatic Assessment Configuration and Screen Time where granted | `app/ios/Runner/AppDelegate.swift`, `app/ios/NazahaMonitor` |
| Backend | Postgres on Supabase (Frankfurt), PL/pgSQL | `supabase/migrations` |
| Microsoft sign-in | Supabase Edge Function (Deno) | `supabase/functions/nz-microsoft-login` |
| University and owner panel | One static page, no framework | `docs/admin/index.html` |
| Public record verification | Static page | `docs/verify.html` |

## The app in layers

Imports point one way: `ui` uses `core`, `core` never imports `ui`, and nothing imports `main.dart`. There are no import cycles.

| Folder | Holds |
| --- | --- |
| `app/lib/main.dart`, `config.dart` | Start-up and build-time values. `main.dart` tells `core/app_flow.dart` which screens are "sign-in" and "home". |
| `core/api.dart`, `client_log.dart`, `remote_config.dart` | The only HTTP client, the table of `NZ_*` error messages, silent failure reports, server-driven settings. |
| `core/app_flow.dart`, `session_store.dart`, `login_route.dart`, `ms_auth.dart`, `device_meta.dart` | Where a session starts and ends, the keystore, and the two ways to sign in. |
| `core/student_controller.dart`, `proctor_controller.dart` | One loop per role; screens listen to them and hold no exam logic. |
| `core/event_queue.dart`, `server_clock.dart`, `qr_token.dart`, `uuid.dart` | Events kept on disk until sent, server-aligned time, the rotating check-in codes. |
| `core/ble.dart`, `signal.dart`, `hall_presence.dart`, `device_radar.dart`, `device_kind.dart`, `distance_calibration.dart` | Bluetooth: beacons, signal smoothing, who is in the hall, and unknown devices nearby. |
| `core/lock_bridge.dart` | The one channel (`nazaha/lock`) to Kotlin and Swift. |
| `ui/auth`, `ui/student`, `ui/proctor`, `ui/owner`, `ui/shared` | Screens by role. `ui/widgets.dart` holds the shared buttons, cards and messages and re-exports `status_info.dart` and `medical_note.dart`; `ui/theme.dart` the palette. |

How the pieces meet:

- **Starting and ending a session.** A session starts in three steps, which `startSession` performs: the answer is saved in the keystore by
  `SessionStore`, the token is handed to native code through `LockBridge.configure`, and the home screen for the role is
  returned. `signOutToLogin` is the single way out; it also runs when the server answers `NZ_AUTH` or `NZ_DEVICE_REVOKED`.
- **Student loop.** `StudentController` sends a heartbeat, follows the session state it gets back, asks `LockBridge` to
  start or stop exam mode, and empties `EventQueue`. With no internet it follows the proctor's beacon instead.
- **Proctor loop.** `ProctorController` polls the hall list every three seconds, rings through `LockBridge.ring` when a
  student turns red, advertises the session beacon and relays the student beacons it hears.
- **Lock bridge.** Dart decides, native code enforces and keeps reporting while Dart is not running. A platform that
  lacks a method answers with a default that blocks nothing. `LockBridge.state` is how the app learns whether the lock
  is really enforced; proctors only see "locked" when it is.

## Access model

- **Functions only.** Tables live in the `nazaha` schema, which is not exposed; RLS is on with no policies. Clients call
  `public.nz_*` functions, which are `SECURITY DEFINER` with an empty `search_path`.
- **Tokens.** `nazaha.auth(token, roles[])` checks the token and role on every call. Only a SHA-256 hash is stored.
  Student and proctor sessions slide (30 and 14 days); panel sessions last 12 hours and need a one-time code each time.
- **Isolation.** Every query is scoped to the caller's institution, and a dean's to the faculty.
- **Roles.** Student, proctor, dean (reports and appeals of one faculty), admin (one university), and platform
  owner, who has separate sessions bound to a Microsoft account id.
- **Sign-in limits.** Failed attempts are counted per account and per address; the function returns
  `{"error": "NZ_..."}` instead of raising, so the count is committed.
- **Medical notes.** Proctors see that a note exists; opening the text is logged.

## Sign-in

The app sends the typed address to `nz_login_route`, which answers with the university, its sign-in method and its Microsoft
tenant (`app/lib/core/login_route.dart`). Joining a university is a row in `nazaha.institutions` and needs no app update.
The answer describes the university only, never whether the address has an account. The Microsoft button skips this step and
uses the default university of the build.

- **Microsoft.** One button for every joined university. The app obtains an `id_token` with PKCE from the
  `organizations` endpoint. The Edge Function verifies the signature, audience and that the issuer is the token's own
  tenant; the database then finds the university that owns that tenant, checks the address is on a domain of the same
  university, and issues a Nazaha session. A trigger on `nazaha.institutions` keeps tenants and domains from being
  shared between universities. The panel uses the same function.
- **Password.** The admin issues random ten-character activation codes with `nz_admin_issue_codes`. Codes are stored
  hashed, work once and expire after 14 days. The student exchanges one for a password with `nz_activate`.

A student account is active on one phone at a time. The proctor sees a "new phone" note when the phone was linked recently.

## An exam

1. The proctor opens a session and scans each student's QR code, an HMAC over the device id and a 15-second step. A
   six-digit code that changes every minute is the manual alternative. A valid scan checks the student in.
2. The proctor starts the session. Phones enter exam mode and send heartbeats and events.
3. The proctor handles what needs attention with `nz_decide`, then ends the session, which releases every phone.
4. The record carries a verification code that anyone can check on `docs/verify.html`; it shows totals, not names.
   Students can appeal a violation within 14 days.

`nazaha.student_status(session_student, session)` is the only source of what a proctor sees, and `nazaha.status_rank`
orders it. `app/lib/ui/status_info.dart` maps each value to a label and colour.

- **Alerts** are red and ring the proctor's phone. One raised by an event stays until the proctor decides, and a lesser
  one never replaces it.
- **Warnings** (`session_students.warning`) are amber and ask the proctor to look. They accuse nobody, and clear after
  three minutes or with the `checked` decision.

## Events and offline behaviour

- The phone stores events before sending them (`event_queue.dart`, and the native queues for the background) and gives
  each a UUID, `eid`. The server keeps it as `events.client_id`, unique per account, so a retry is stored once and cannot
  reopen a settled alert.
- An event is filed under the exam the student was in when it happened. Late arrivals are marked `late`.
- The proctor's phone advertises the session state over Bluetooth, so student phones follow it without internet. Student
  phones advertise too, and the proctor's phone relays what it hears with `nz_ble_seen`. The beacon layout is described in
  `ble.dart` and mirrored in `NazahaBeacon.kt` and `AppDelegate.swift`.

## Database changes

Migrations are numbered and applied in order. A change to part of an existing function goes through `nazaha._patch`, which
fails when its anchor text is missing. Checks live in `supabase/tests` and roll back everything they write.

## Build and release

| Workflow | Purpose |
| --- | --- |
| `screenshots.yml` | `flutter analyze` (zero issues), unit tests, UI screenshots |
| `android-check.yml` | Builds the `play` bundle and the `full` APK and checks what each declares |
| `android-play.yml` | Manual release bundle of the `play` flavor for Google Play, as an artifact; signed when the upload-key secrets are set |
| `server-tests.yml` | Database rebuilt from the migration files, SQL checks, rollbacks, Edge Function unit tests |
| `panel-tests.yml` | The panel in headless Chromium against that database |
| `ios-ipa.yml` | Manual iOS build, signed when the secrets are set |
| `testflight.yml` | Manual TestFlight upload; records the Shorebird release |
| `android-apk.yml` | Manual APK of the `full` flavor, published as the `android-latest` prerelease |
| `shorebird-patch.yml` | Manual over-the-air Dart patch, with confirmation |

The shared toolchain steps are in `.github/actions/flutter-project`. Changes to Kotlin, Swift, entitlements or permissions
need a new build; Dart-only changes can ship as a patch.

## Decisions

- **Rules on the server.** Statuses and limits change in SQL and reach every installed app at once.
- **iOS monitoring by default.** The app reports what happens during the exam; confinement is used once Apple grants it.
- **No exemptions.** Every account, including the platform owner's, is treated the same during an exam.
- **Licensed, not sold.** Usage is reported per university as active students per period, which is the basis for invoices.
