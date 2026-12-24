# Nazaha: App Store submission audit

Date: 24 Dec 2026. Branch `team/app-store` (from `cleanup-dec`). Build audited: 35 on TestFlight, read as source.

**Verdict: no-go today with build 35.** It would be rejected for the silent background audio and because the
reviewer cannot get in; with the fixes in section 5 (one of them already written on `team/ios-background`) a
first-round approval is plausible but not certain, mainly because of account deletion and the individual account.

Method: Apple's pages were fetched today through a tool that answers from the page text (several documentation
pages only load as their `.md` twin). The App Review Guidelines page reads "Last Updated: October 16, 2026". Nothing
was checked in App Store Connect, on a phone, or in a built IPA. File and line numbers are from `cleanup-dec`.

## 1. Sources read today

| Topic | Page |
|---|---|
| Guidelines 2.1, 2.3, 2.5, 3.2, 4.8, 5.1, After You Submit | https://developer.apple.com/app-store/review/guidelines/ |
| What App Review needs (demo account, demo mode) | https://developer.apple.com/help/app-review/before-submitting-for-review/complete-review/ |
| Review times, common rejections | https://developer.apple.com/distribute/app-review/ |
| Account deletion | https://developer.apple.com/support/offering-account-deletion-in-your-app/ |
| App Privacy definitions | https://developer.apple.com/app-store/app-privacy-details/ |
| Required reason API | https://developer.apple.com/tutorials/data/documentation/bundleresources/describing-use-of-required-reason-api.md |
| Background modes | https://developer.apple.com/documentation/xcode/configuring-background-execution-modes.md |
| Screenshot sizes | https://developer.apple.com/help/app-store-connect/reference/screenshot-specifications |
| Version and review fields, limits | https://developer.apple.com/help/app-store-connect/reference/app-information/platform-version-information/ |
| App information fields | https://developer.apple.com/help/app-store-connect/reference/app-information/app-information/ |
| Age rating | https://developer.apple.com/help/app-store-connect/reference/app-information/age-ratings-values-and-definitions/ , https://developer.apple.com/help/app-store-connect/manage-app-information/set-an-app-age-rating/ |
| Export compliance | https://developer.apple.com/documentation/security/complying-with-encryption-export-regulations.md |
| Family Controls entitlement | https://developer.apple.com/documentation/familycontrols/requesting-the-family-controls-entitlement.md |
| Assessment entitlement | https://developer.apple.com/documentation/automaticassessmentconfiguration.md |
| Unlisted distribution | https://developer.apple.com/support/unlisted-app-distribution/ |

Not retrieved: the per-code definitions of the required-reason codes (the pages returned an error), so row 16 is
my reading, not a checked fact. The guidelines have no section on "apps for one organisation" any more; the
3.2 rows below rest on 3.2.2(v) plus the unlisted-distribution page.

## 2. Audit table

Verdict: pass / risk / fail. "Note" means the answer is in the review notes in `store/app-store.md`.

| # | Guideline | Apple requires | What the app does | Verdict | Fix or note |
|---|---|---|---|---|---|
| 1 | 2.5.4 background | Background modes only for their purpose; `audio` means audible content ([modes](https://developer.apple.com/documentation/xcode/configuring-background-execution-modes.md)) | `audio` declared (`app/tool/setup_native.py:120`); a zero-volume loop from check-in to the end (`AppDelegate.swift:398-411`, started at `:308`, proctor at `:152-155`) | **fail** | Ship the build from `team/ios-background` (commit 9286601: Bluetooth link, `audio` removed). No wording rescues the loop. |
| 2 | 2.5.4 Bluetooth modes | Same rule | `bluetooth-central`, `bluetooth-peripheral`; on build 35 the student only advertises in the foreground (`core/ble.dart:229`), so `bluetooth-peripheral` has little real use; on `team/ios-background` both carry the exam link | risk on 35, pass after | Note (BACKGROUND MODES). |
| 3 | 2.1(a) access | A login needs a working demo account; a demo mode may replace it for apps with sensitive data ([help](https://developer.apple.com/help/app-review/before-submitting-for-review/complete-review/)); the guideline text itself asks for Apple's prior approval of a demo mode | Demo buttons exist (`ui/auth/login_steps.dart:152`, `login_screen.dart:188`) but are off in production: the local copy of production returns `"demo_button": false`. Each tap creates a real account in the `demo` institution | **fail** today, risk after | Owner switches the button on before submitting and leaves it on. Note (REVIEW ACCESS) describes them as one-tap accounts on the live server. If Apple still asks for a username and password, see decision D3. |
| 4 | 2.1 completeness | Working links, real support contact | Support URL in the old pack is the privacy page; `nazaha.unimate.my` has `/`, `/privacy.html`, `/verify.html`, no support page; the in-app support item says "through your university" (`ui/shared/app_menu.dart:56-66`) | **fail** | Create `/support.html` (content in the pack, section 3). Compatible with the owner's decision that students go through their university. |
| 5 | 2.3 / 2.3.1 metadata | Listing must match what the app does | Old listing says the phone "stays inside Nazaha", "released", keywords `قفل`, `lock`; the iPhone build strips the lock entitlements (`.github/actions/flutter-project/action.yml:60-69`) | fail in old pack, **pass** in new | Rewritten: "monitors and reports, does not lock". |
| 6 | 2.3.1 hidden features | No dormant or undocumented features | Server-switched demo button (`config.dart:32`); Screen Time and assessment code linked but inert (`AppDelegate.swift:4-11`); owner panel visible only to the owner | risk | Note (OTHER) names all three. |
| 7 | 2.5.2 code download | No code that changes features | Every iOS build is a Shorebird release (`.github/workflows/testflight.yml:59`) | risk | Note; never patch in a feature Apple has not reviewed. |
| 8 | 2.3.3, 2.3.10 screenshots | App in use, not login; no other platforms' names | Goldens include login screens, an empty camera and "HONOR X8" | pass with new set | `app/test/store_screens_test.dart` (section 6). |
| 9 | 2.4.1 / screenshots: iPad | iPad screenshots required if the app runs on iPad | `flutter create` targets iPhone and iPad; nothing sets the device family (no `TARGETED_DEVICE_FAMILY` anywhere) | **pass** in source since 25 Dec (`setup_native.py` sets `TARGETED_DEVICE_FAMILY = 1`, checked on Flutter's project template, not in a built IPA) | The app may still be run on an iPad in iPhone mode; the demo must not crash there (untested). |
| 10 | 2.5.14 recording activity | Explicit consent and a visible indication while logging activity | First run shows "what is seen / not seen" with one button "فهمت" (`ui/student/student_home.dart:46-58`, `ui/shared/visibility_screen.dart`); login says "by signing in you agree" (`login_screen.dart:327`); exam screen shows a "مراقَب" badge (`ui/student/locked_screen.dart:233`). Nothing is recorded server-side as consent | risk | Note. Stronger: rename the button to "موافق" and store the acceptance (privacy report R5). |
| 11 | 3.2.2(v), limited audience | No arbitrary restriction of who may use the app; apps for a limited group fit unlisted distribution, which names higher-education students ([unlisted](https://developer.apple.com/support/unlisted-app-distribution/)) | Only members of joined universities can sign in | risk | Request unlisted distribution the same day; note says so. If asked: the app is sold to any university, not built for one. |
| 12 | 4.8 login services | Third-party login needs an equivalent private option, except an education app that requires an existing education account | Microsoft university account (`login_screen.dart:210-264`) or a university-issued number and password (`:142`); no sign-up | **pass** | Note (SIGN-IN). |
| 13 | 5.1.1(v) account deletion | Deletion in the app must remove the account record and its personal data, except what the law requires keeping; deactivation is not enough; say what is kept ([page](https://developer.apple.com/support/offering-account-deletion-in-your-app/)) | Menu item (`app_menu.dart:68`, `_delete` at `:114-132`). Server (`nz_delete_account`): password, device link, sessions, medical note removed; name, number, email, faculty stay with `deleted_at`; the dialog says the account is "stopped" (`:118`); per the privacy report the next Microsoft sign-in revives it; 043 keeps the deleted student fully visible to the university | **risk (highest after the fixes)** | Reviewer sees only the app, so it can pass, but the claim must be true. Minimum: (a) dialog text "سيُحذف حسابك من نزاهة: بيانات الدخول وربط الجهاز والملاحظة الطبية. سجلات امتحاناتك السابقة تبقى لدى جامعتك لأنها ملزمة بحفظها."; (b) a deleted account must not come back by itself on the next sign-in; (c) decision D1. |
| 14 | 5.1.1(i) privacy policy | Link in the listing and easy access in the app; must state data, uses, retention, deletion | Text inside the app (`ui/shared/legal_screen.dart`) from the menu and the login screen; public page exists in Arabic only; `AppConfig.privacyUrl` (`config.dart:60`) points to github.io and is unused | risk | Add `/privacy-en.html`; fix the mismatches in section 4. |
| 15 | 5.1.1(ii) purpose strings | Clear and complete | Bluetooth, camera, motion strings present, Arabic only (`setup_native.py:116-118`); app is Arabic-only (`:113-115`) | pass since 25 Dec | `ios/Runner/ar.lproj` and `en.lproj/InfoPlist.strings` carry the three purpose strings and the display name; `CFBundleLocalizations` is `ar`, `en`. The prompt follows the phone language. |
| 16 | Privacy manifest, required-reason API | Declare each category with an approved reason; undeclared use is refused at upload | `PrivacyInfo.xcprivacy:13-27`: UserDefaults `CA92.1`, `1C8F.1`; boot time `35F9.1` (`AppDelegate.swift:233-254` reads `kern.boottime` to detect a restart and reports "restarted" to the server) | pass at upload (build 35 was accepted); low risk on the boot-time reason | The collected-data list matches the label since 25 Dec (ten types). Reason codes still unconfirmed: on 25 Dec Apple's three pages for these keys loaded without the per-code definitions. `35F9.1` covers elapsed time inside the app; reporting "the phone restarted" to the server is derived from boot time and is the one use a strict reading could question. |
| 17 | App Privacy label | Declare everything sent off the device and kept, by you or partners | Old table omits three types; see section 4 | risk | New table in the pack, section 5. |
| 18 | 5.1.1(ix), 5.1.3 sensitive data | Apps needing sensitive information should come from a legal entity; health data never for marketing | Individual developer account; medical note shown to the proctor (`ui/medical_note.dart`, `live_view.dart:103`); monitoring of students | risk | Note explains the note is typed by the university. Durable fix: organisation account (decision D2). |
| 19 | 5.1.2(vi), CallKit | CallKit data not for marketing or data mining | `CXCallObserver` reports only "a call was answered" (`AppDelegate.swift:629`, `:655-662`) | pass | Do not make the app available in China mainland (CallKit there is a known refusal; from experience, not re-read today). |
| 20 | 1.3, 5.1.4, age rating | Kids rules apply to apps aimed at children | University students, some aged 17; no ads, chat, web or user content | pass | All answers None/No, result 4+, no Kids category. |
| 21 | Export compliance | Declare encryption; OS HTTPS is exempt | `ITSAppUsesNonExemptEncryption = false` (`setup_native.py:128`); HTTPS and SHA-256 hashing only | pass | A yearly self-classification report may be required by US rules (Apple's note): legal question. |
| 22 | Family Controls entitlement | Account Holder requests it for the app and again for each Screen Time extension; Apple reviews | Code present, entitlement stripped; CI cannot build the extension | not needed for this submission | Request after the app is on the store. |
| 23 | Assessment entitlement | For an educational app that delivers exams to students | Nazaha delivers no exam content (`docs/apple-aac-request-draft.md` says so) | not needed; low odds | Draft still promises "the phone stays inside Nazaha" and gives the privacy page as website and a github.io link; update before sending. |
| 24 | 2.3.7 name | Accurate, no unverifiable claims, 30 characters | "نزاهة - امتحانات بلا غش" | risk | New name in the pack. "نزاهة" is also the name of Saudi Arabia's anti-corruption authority: check the Saudi store before selling there (from memory, not verified). |

## 3. What the reviewer will actually do, and where it breaks on build 35

1. Opens the app: Arabic login. The demo buttons depend on a server flag, which was on in production on 24 Dec 2026 and must stay on for the whole review; with it off and no credentials this is a 2.1 rejection.
2. With the buttons on: proctor demo with 40 simulated students works on one device. Student demo shows a QR and
   nothing more without a second device: the video covers it.
3. Static check of the binary: `audio` in `UIBackgroundModes`, no audio feature in the listing: rejection 2.5.4.
4. Tries "حذف الحساب" in the demo: works for both demo roles (refused only during a running exam).

## 4. App Privacy: code against policy

Label answers are in the pack. Mismatches to fix before submitting, each with its owner:

| # | Policy or label says | Code does | Owner |
|---|---|---|---|
| 1 | Account can be deleted | Fixed by migration 053 (not deployed yet): the sign-in identity is erased and never revived; the university keeps its exam record marked deleted | deploy 053 |
| 2 | Magnet check: only the result is kept | Peak and baseline readings are sent with the sweep (`core/proctor_controller.dart:346`) | privacy |
| 3 | No mention of Shorebird | Patch check at every launch sends IP and app identifiers to Shorebird | privacy |
| 4 | "With his consent at sign-in" | No recorded consent | student experience |
| 5 | Visibility screen lists "camera was used" | Android only | student experience |
| 6 | Silent audio described | True for 35; already rewritten on `team/ios-background` | done there |
| 7 | One contact address | Three spellings: `mohammadshaneek0@gmail.com` (policy, git), `mohammadshaneek99@gmail.com` (Apple account in the AAC draft), and a third in the owner's own records | owner (D4) |
| 8 | In-app policy text | Shorter than the public page and names a different contact (the registrar) | privacy |
| 9 | Old label: 7 types | Also sent: screen/unlock/lift/call signals, appeal text and hall names, sweep readings | fixed in the pack; manifest to follow |

Health: the note is typed in the web panel, never in the app, so by Apple's definition of "collect" the app
arguably does not collect it. I kept it declared because the manifest and the policy already do, and
under-declaring is the worse error.

## 5. Go / no-go for build 35

Must be fixed first:
1. Silent audio: build from `team/ios-background`, after the two-phone test in that report passes.
2. Demo button on in production for the whole review.
3. iPhone-only device family.
4. `/support.html`, and one working contact address everywhere.
5. Owner's own rule: nothing is released before Sunday's exam; build 35 has not run on a real phone.

Likely questions that the notes answer: 3.2 limited audience, 4.8, 2.5.14, dormant frameworks, Shorebird,
Health in the label.

Remaining risk after the fixes: 5.1.1(v) if Apple tests deletion deeply or a student complains; 5.1.1(ix)
individual account; 2.1 if the reviewer insists on typed credentials.

Timing (Apple's figures): 90% of submissions reviewed within 48 hours. Plan for one rejection round.

## 6. Screenshots

Required today: at least one for "iPhone with Dynamic Island (medium)", 1179 x 2556 or 1206 x 2622; a large set
(1320 x 2868, 1290 x 2796 or 1260 x 2736) is otherwise scaled from the Face ID large set, so I provide it too.
1 to 10 per size, PNG or JPEG, no alpha channel. iPad 13-inch only if the app runs on iPad.

The existing goldens (`app/test/screens_test.dart`, branch `screenshots`) are real screens but cannot be uploaded:
RGBA, one size, no captions, and several are login or empty-camera screens. Added:
`app/test/store_screens_test.dart`, self-contained, which renders six screens under a caption at both sizes in
Arabic and English and writes opaque RGB PNGs to `app/screenshots/store/<locale>/<size>/`. It runs with the unit
tests, so the files land on the `screenshots` branch under `store/`. It repeats about forty lines of helpers from
`screens_test.dart` because I was not to edit that file; moving them to a shared file is a job for its owner.

## 7. Decisions for the owner

- D1. May "delete account" really erase the student's name, number and email from Nazaha (keeping exam records
  under a code the university can still match), or must the university keep the full identity as decided on 24 Dec?
- D2. Will you submit from the personal account now, or wait for a registered company account?
- D3. If Apple asks for a typed username and password, may a permanent review account be created in the demo
  university?
- D4. Which email address is the real one for Apple, the policy and the support page?
- D5. Unlisted distribution (link only) or a public listing?
- D6. Keep "Health" in the privacy label, or remove it on the ground that the app never collects the note?

## 8. What I could not test

App Store Connect itself (field behaviour, whether the name is free), the 100-byte keyword rule with Arabic text,
a real review, the app on an iPad, the built IPA's Info.plist and embedded plugin manifests, the two-device demo
flow, and whether the demo buttons survive a reviewer's network. The review-note steps were written from the
source code, not from a run.
