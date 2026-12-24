# Retention schedule (proposal)

Draft for legal review. Annex 2 of the data processing agreement. The university sets the periods; the
defaults below apply when it sets none. "Today" is what the system does on 24 Dec 2026: apart from the three
short-lived logs, nothing is erased automatically, so until the purge described at the end is built the
operator applies this schedule by hand at the end of each semester on the university's written instruction.

| Data | Default period | Starts | Why this long | Today |
| --- | --- | --- | --- | --- |
| Detailed events of a student with no violation and no objection in that exam (screen, battery, exits, lifts, calls, application name) | 90 days | end of the exam | covers the objection window (14 days) and the grade-review period | kept without limit |
| Exam record of a student with no violation: hall, seat, check-in, result of inspection | 12 months | end of the exam | answers a later question about attendance in that academic year | kept without limit |
| Exam record and events where a violation was recorded or an objection filed, with the objection and the decision | until the disciplinary case closes, then 12 months; at most 5 years | end of the exam | evidence for the disciplinary process and any court review; the university's disciplinary rules may set another period | kept without limit |
| Inspection readings (magnetic and Bluetooth numbers) | 30 days | the inspection | only needed to check the detector | kept without limit |
| Medical note | until its end date, erased the next day; never past the end of the academic year | entry | the purpose ends with the exception | kept until cleared by the administrator; expired notes stay |
| Record that a proctor viewed a medical note | 12 months | the viewing | audit of access to health data | kept without limit |
| Student account: name, number, faculty, email | 12 months after the student's last exam on Nazaha, or on the university's list of graduates and leavers, whichever is first | last exam | no purpose without exams | kept without limit; "delete account" erases the sign-in identity (migration 053) and leaves the exam record |
| Phone details: model, system and application version; revoked devices | 90 days | the device is replaced or revoked | explains a "new phone" alert | kept without limit |
| Sign-in sessions | erased 30 days after expiry or sign-out | expiry | security review of recent sign-ins | never erased |
| Sign-in attempts with IP address | 24 hours | the attempt | rate limiting | 1 day, erased when a later attempt arrives |
| Sign-in error reports | 14 days | the report | fault finding | 14 days, erased when a later report arrives |
| Staff accounts: proctors, administrators, faculty officers | 12 months after the account is disabled; their name stays on exam records for the record's own period | disabling | accountability for decisions | kept without limit |
| Actions log of proctors and administrators | as the exam record it belongs to; actions outside an exam 24 months | the action | audit | kept without limit |
| Exported files on the administrator's computer | the university's own rule; proposed 30 days for activation codes | export | codes expire | outside the system |
| Backups | 30 days, rolling | the backup | recovery | encrypted; no fixed period |
| Invoices and usage counts (no student names) | as tax and accounting law requires | issue | legal duty | kept without limit |
| Trial accounts and exams | 2 days | creation | demonstration only | 2 days, automatic |
| Everything, at the end of the contract | exported to the university, then erased within 30 days; backups within a further 30 | end of contract | agreement clause 13 | by hand |

## Rules

1. A period may be shortened by the university at any time and lengthened only for a stated legal reason.
2. A legal hold (an open disciplinary case, a court order, a regulator's request) suspends erasure for the
   records it names; the university records the hold and lifts it in writing.
3. Erasure means removal from the database; backups age out within the backup period. Counts with no names
   may be kept for statistics.
4. An individual erasure request the university accepts is carried out within 10 working days, except for
   records under rule 2 or still inside a period the university's rules require.
5. The periods are stated in the student notice.

## What must be built

A per-university retention setting and a daily purge with a log entry of counts; real erasure on "delete
account" and an erase action for the university; automatic removal of expired medical notes.
