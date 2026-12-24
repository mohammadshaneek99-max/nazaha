# Nazaha data map (one page, for the university's IT and legal offices)

Describes the system as built on 24 Dec 2026. Controller: the university. Processor: Nazaha's operator.

## What Nazaha does

A student signs in once, shows a QR code at the hall door, and keeps the application open with the screen off
until the exam ends. The proctor's phone shows a live list with alerts. The university uses a web panel.

## Data

| Data | Source | Purpose | Seen by | Kept today |
| --- | --- | --- | --- | --- |
| Name, university number, faculty, university email, role | the university's file, or Microsoft sign-in | identify students and staff | proctors of the exam, administrator, faculty officer (own faculty) | until the university removes it |
| Phone make, model, OS version, application version | the phone, at sign-in | one phone per student | proctors of the exam, administrator, faculty officer | until the university removes it |
| Sign-in: token (hashed), IP address of each attempt | the phone or browser | security | nobody; database only | sessions 12 hours to 30 days; attempts 1 day |
| Exam presence: hall, seat, check-in time, screen and lock state, battery, connection | the phone, from check-in to the end | the exam record | proctors of the exam, administrator, faculty officer | no limit |
| Events: leaving the application, unlocking, power-off, restart, phone lifted, call answered; Android also back camera on and the name of the application opened | the phone, during the exam | evidence | the same | no limit |
| Proctor decisions; inspection result with magnetic and Bluetooth readings | the proctor's phone | evidence, audit | administrator, faculty officer | no limit |
| Medical note (health data): short text, end date, author | the administrator | tell the proctor what is permitted | administrator (text), proctors of the exam (text, each viewing logged), faculty officer (that one exists) | until cleared |
| Objection: the student's text and the decision | student, administrator | right to object | student, administrator, faculty officer | no limit |
| Sign-in error reports: code and message, no name | the phone | fault finding | operator | 14 days |
| Usage counts and invoices | the system | billing | operator, administrator | no limit |

Not collected: location, pictures, sound, messages, contacts, screen content, the caller's number.
The proctor's phone scans nearby Bluetooth devices to find a hidden one; those readings stay on that phone.

## Where the data is

| Place | What | Country |
| --- | --- | --- |
| Supabase (database, API) | everything in the table | Germany (Frankfurt) |
| Encrypted backups, private GitHub repository | everything in the table, encrypted | United States |
| Student's phone | own account, unsent events | with the student |
| Proctor's phone | the live list while the exam runs; notifications naming a student | with the proctor |
| Administrator's computer | exported CSV files (codes, logs, reports) | the university |

## Other recipients

| Party | Receives | Why |
| --- | --- | --- |
| Microsoft | the sign-in itself | university account sign-in |
| GitHub Pages, Hostinger | IP address of anyone opening the panel or public pages | page hosting |
| Google Fonts | IP address of anyone opening the panel or the verification page | fonts |
| Shorebird | IP address and application identifier at each launch | application updates |
| Apple, Google | what their stores collect | distribution |

A public page lets anyone holding the 12-character code printed on an exam record confirm it: course, hall,
times and totals. No names.

## Access

- Every request carries a token; the server checks the role and limits results to the caller's university.
  Tables are not reachable directly.
- Administrators and faculty officers sign in with a second step.
- Nazaha's operator administers the hosting and can technically reach all data. The agreement limits this to
  the university's instructions, service recovery and incident response, with a record of each access.

## Open points a reviewer should know

1. No automatic deletion yet; the proposed schedule is in `retention`.
2. "Delete my account" disables the account and removes the password, phone model and medical note; name,
   number, email and exam records stay with the university.
3. Hosting is outside the country; the transfer ground must be recorded in the agreement.
4. Panel reads are not logged; proctor and administrator actions are.

Contacts: university data protection officer [ ]; Nazaha operator [ ].
