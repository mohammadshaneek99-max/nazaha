# Nazaha — architecture

Nazaha keeps students' phones out of paper exams. The student's phone is locked
(or, where the OS does not allow a lock, monitored) from check-in until the exam
ends, and every deviation reaches the proctor in the hall within seconds.

## Components

| Part | Stack | Location |
| --- | --- | --- |
| Mobile app (student and proctor) | Flutter 3, Dart | `app/lib` |
| Android lock | Kotlin: accessibility guard, foreground service, on-device VPN, call screening | `app/android/app/src/main/kotlin/jo/nazaha` |
| iOS lock | Swift: Automatic Assessment Configuration, Screen Time shield, monitor mode | `app/ios/Runner/AppDelegate.swift`, `app/ios/NazahaMonitor` |
| Backend | Postgres on Supabase (Frankfurt), PL/pgSQL | `supabase/migrations` |
| Microsoft sign-in | Supabase Edge Function (Deno) | `supabase/functions/nz-microsoft-login` |
| Institution and owner console | Single static page, no framework | `docs/admin/index.html` |
| Public record verification | Static page | `docs/verify.html` |

## Security model

- **No direct table access.** All tables live in the `nazaha` schema, which is not
  exposed. RLS is enabled with no policies. The only entry points are
  `SECURITY DEFINER` functions in `public` named `nz_*`, each with
  `search_path = ''`.
- **Bearer tokens, hashed at rest.** `nazaha.auth(token, roles[])` validates the
  token and the caller's role on every call. Only the SHA-256 of a token is stored.
- **Sliding expiry** for students (30 d) and proctors (14 d); fixed 12 h for
  admins and deans, who must also pass TOTP on every panel session.
- **Institution isolation.** Every query is scoped by the caller's
  `institution_id`; deans are further scoped to their faculty (`nazaha.scope_faculty`).
- **Rate limiting** that survives failure: limited functions return
  `{"error": "NZ_..."}` instead of raising, so the failed attempt is committed.
- **Rotating check-in codes.** The student QR is an HMAC over the device id and a
  15 s step; the manual fallback rotates every 60 s.
- **Spoofing cross-check.** A device that reports "locked" but is not heard over
  Bluetooth by the proctor's phone for 3 minutes is flagged `unseen`.
- **Medical notes** are never broadcast; proctors see a flag and every view of the
  text is logged.
- **Platform owner** tokens require a registered tenant, a matching email domain and
  the Microsoft `oid` bound on first sign-in.

## Student status

`nazaha.student_status(session_student, session)` is the single source of truth
for what a proctor sees. The app maps each value to a label and colour in
`app/lib/ui/status_info.dart`; red values ring the proctor's alarm.

## Offline behaviour

The proctor's phone advertises the session state over BLE. A student phone that
loses the network locks on a nearby "running" beacon and its heartbeats are
relayed by the proctor's phone (`nz_ble_seen`). Beacon layout is defined once and
mirrored in `ble.dart`, `NazahaBeacon.kt` and `AppDelegate.swift`.

## Database changes

Migrations are numbered and applied in order. Each migration that changes
behaviour ends with a self-check block that exercises the new code against real
functions, raises `CHECK_OK` on success so its data rolls back, and aborts the
whole migration on any other error. Patches to existing functions go through
`nazaha._patch`, which fails if its anchor text is missing.

## Build and release

| Workflow | Purpose |
| --- | --- |
| `screenshots.yml` | `flutter analyze` (zero issues required), unit tests, UI screenshots |
| `android-check.yml` | Kotlin compile check |
| `ios-ipa.yml` | iOS compile check |
| `testflight.yml` | Manual TestFlight upload; records the Shorebird release |
| `android-apk.yml` | Manual APK build, published as release `android-latest` |
| `shorebird-patch.yml` | Manual over-the-air Dart patch with explicit confirmation |

Native changes (Kotlin, Swift, entitlements, permissions) need a new store build;
Dart-only changes can ship as a Shorebird patch.

## Decisions

- **Server-side status, thin clients.** Rules change in SQL and apply instantly to
  every installed app without review.
- **Monitor mode on iOS** until Apple grants the Assessment Mode entitlement:
  the phone is not confined, but every exit is detected and rings the student's
  bell and the proctor's alarm.
- **Visible exemptions only.** Exempt accounts (platform owners) appear as
  `exempt` to proctors and in the session record; nothing is hidden from the
  institution.
- **Rent, not sell.** Usage is reported per institution as active students per
  period, the basis for licence billing.
