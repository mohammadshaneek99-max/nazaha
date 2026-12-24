# Breach response plan

Draft for legal review. Annex 6 of the data processing agreement. The clock starts when anyone at the operator
or the university first knows or suspects that personal data was seen, changed, lost or sent by or to someone
without the right to it.

## 1. People

| Role | Who | Does |
| --- | --- | --- |
| Incident lead (operator) | [name, 24 h telephone] | runs this plan, keeps the timeline, is the only voice to the university |
| University data protection officer | [name, 24 h telephone] | decides on notices, signs them, speaks to the regulator |
| University system administrator | [name] | acts in the panel: accounts, devices, exams |
| Head of exams | [name] | decides whether running exams continue with phones handed in |

## 2. Deadlines

| Country | Regulator | Deadline to the regulator | Deadline to the persons affected | Source |
| --- | --- | --- | --- | --- |
| Jordan | Personal Data Protection Unit, Ministry of Digital Economy and Entrepreneurship | 72 hours from discovery, when severe harm is likely | **24 hours** from discovery | Law 24/2023, Art. 20 |
| Saudi Arabia | SDAIA, through its national platform | 72 hours from awareness, when harm is possible | without undue delay, when damage is possible | PDPL Art. 20; Implementing Regulations Art. 24 |
| UAE | UAE Data Office | period to be set by the Executive Regulations (not issued); notify at once | at once, when privacy is affected | Decree-Law 45/2021, Art. 9 |
| Egypt | Personal Data Protection Centre, portal or hotline | 72 hours; immediately if national security is touched | 3 working days after the Centre is notified | Law 151/2020 and Decree 816/2025 |

The operator tells the university within 12 hours in every country, so that the shortest deadline (24 hours,
Jordan) can be met. When in doubt whether harm is "severe", notify.

## 3. Steps

**Hour 0 to 1: contain.** The incident lead opens a timeline (time, fact, who, evidence) and does only what
stops the loss:

| What is exposed | Shut off |
| --- | --- |
| One panel or proctor account | deactivate the account; reset its second step; all its sessions end |
| One student's phone or code | revoke the device from the panel; the student signs in again |
| The database password, service key or server-function secret | rotate it at the host; restart the function |
| A repository secret (build, update or backup key) | revoke it at its issuer; stop the build and update workflows; an update key in the wrong hands can change the application on students' phones, so application updates stay frozen until a clean build is released |
| The whole service, cause unknown | pause the project at the host; exams continue with phones handed to the proctor |
| A lost export file or a lost staff phone | the university recovers or wipes the device; the account is deactivated |

Nothing is deleted or "cleaned" at this stage. Logs and the database state are evidence.

**Hour 1 to 12: assess and tell the university.** Establish: which universities; which kinds of data
(identity, exam records, medical notes, sign-in data); how many people; from when to when; whether the data
left the system; whether it is still happening. Sources: the actions log, sign-in attempts with IP
addresses, the host's access logs. The incident lead calls and emails the university contacts with these
facts, marked as known or not yet known.

**Hour 12 to 24: decide and notify people (Jordan).** The university's data protection officer decides
whether to notify. The notice to students and staff says, in plain Arabic: what happened and when, which of
their data was involved, what has been done, what they should do (for example change their university
password if sign-in data was involved), and whom to contact. It goes by university email and, for an exam
day, by announcement.

**By hour 72: notify the regulator.** The university files the notice with: source and mechanism of the
breach, categories and number of persons and records, likely consequences, measures taken and planned, and
the data protection officer's contact. The operator supplies the technical facts in writing.

**Days 3 to 30: repair and report.** Fix the cause, restore from backup if data was changed, re-enable what
was shut off, and give the university a written report: timeline, cause, scope, measures, and what changes so
it cannot recur. Both parties record the breach in their registers even when no notice was required.

## 4. Special cases

- **Medical notes involved:** treat as severe harm in every country; notify the persons concerned.
- **During an exam:** the head of exams decides at once; the default is to continue on paper with phones
  handed in, and to mark the session in the record as interrupted.
- **Breach at a sub-processor** (host, sign-in, update service): the same plan applies from the moment the
  operator learns of it; the operator obtains the sub-processor's report.
- **Wrong recipient inside the university** (a faculty officer saw another faculty, an export sent to the
  wrong person): a breach; follow steps 1 to 4 at the appropriate scale.

## 5. Known limits today

Reading data in the panel is not logged, so the scope of a stolen administrator session cannot be proven;
until that changes, assume everything that account could see was seen. There is no automatic alert on unusual
access; detection depends on reports from people.

## 6. Test

Once a year the two contacts run a one-hour exercise with an invented incident and correct this plan.
