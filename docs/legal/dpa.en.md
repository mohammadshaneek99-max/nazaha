# Data Processing Agreement (template)

Draft for legal review. Text in [brackets] is filled in before signing. The Arabic version governs.

**Between**

1. [University name], [address], represented by [name, title] (the "University", the controller), and
2. [Registered name of Nazaha's operator], [registration number], [address], represented by [name, title]
   (the "Processor").

This agreement is part of the service contract dated [date] (the "Contract") and prevails over it on the
protection of personal data.

## 1. Definitions

"Personal data", "processing", "controller", "processor", "sensitive data" and "breach" have the meaning given
by the data-protection law that applies to the University (the "Law"): [Jordan: Personal Data Protection Law
No. 24 of 2023 / Saudi Arabia: Personal Data Protection Law, Royal Decree M/19 / UAE: Federal Decree-Law No.
45 of 2021 / Egypt: Law No. 151 of 2020], with its regulations. "Nazaha" means the phone application, the web
panel and the servers behind them.

## 2. Subject, purpose and duration

2.1 The Processor processes personal data only to operate Nazaha for the University: confirming that a
student's phone stays inside the application during an in-hall exam, showing this to the proctor, and keeping
the exam record.

2.2 The data, the persons concerned, the recipients and the retention periods are set out in Annex 1 (data
map) and Annex 2 (retention schedule). The Processor adds no category of data without the University's written
approval.

2.3 Processing lasts for the term of the Contract and ends as clause 13 provides.

## 3. The University's instructions

3.1 The Processor acts only on the University's documented instructions: this agreement, the settings the
University chooses in the panel, and written requests from the contacts in Annex 4.

3.2 The Processor does not use the data for its own purposes, does not sell it, does not use it for
advertising or to train models, and does not combine it with data of another university.

3.3 If the Processor believes an instruction breaks the Law, it says so in writing before acting.

3.4 The University confirms that it has a lawful basis for the processing, that it has issued the exam
instruction that makes Nazaha part of its exam rules together with the alternative of handing the phone to
the proctor, and that it has given students the notice in Annex 3.

## 4. Confidentiality and access by the Processor's staff

4.1 Only persons named in Annex 4 may reach production data, each bound in writing to confidentiality that
survives the end of their work.

4.2 The Processor opens production data only (a) on a written request from the University, (b) to restore the
service, or (c) to investigate a security incident. Each access is recorded with date, person, reason and the
data touched, and the record is given to the University on request.

4.3 Production data is not copied to development or test environments.

## 5. Security

The Processor maintains at least the following and tells the University before weakening any of them:

- encryption in transit for every connection and encryption at rest on the host;
- no direct client access to tables; every call authenticated, checked for role and limited to the caller's
  university;
- passwords and tokens stored only as hashes; two-step sign-in for every panel account;
- sessions that expire; one phone per student; rate limits on sign-in;
- a record of proctor and administrator actions that cannot be edited from the panel;
- encrypted backups with a tested restore, kept [30] days;
- a security review before each release and an independent penetration test [once a year].

## 6. Sub-processors

6.1 The University approves the sub-processors in Annex 5. The Processor binds each of them to obligations no
lower than this agreement and remains liable for them.

6.2 The Processor gives [30] days' written notice before adding or replacing a sub-processor. The University
may object on reasonable data-protection grounds; if the parties do not agree, the University may end the
Contract without penalty.

## 7. Location of the data and transfers abroad

7.1 The data is stored at [location, country]. It is not moved to, or made reachable from, another country
except as Annex 5 lists.

7.2 Where the storage location is outside the University's country, the parties record the legal ground for
the transfer in Annex 5 before any student data is loaded: [Jordan: the Council's approved list or permit, or
the student's informed consent under Article 15 / Saudi Arabia: SDAIA's standard contractual clauses and a
transfer risk assessment / UAE: Article 22 or 23 / Egypt: the Centre's licence for that destination].

7.3 If the Law or a regulator requires storage inside the University's country, the Processor moves the data
there within [90] days of the University's written request, or the University may end the Contract without
penalty.

## 8. Sensitive data

8.1 Medical notes are entered only by the University, in the shortest form that tells the proctor what is
permitted (for example "hearing aid"), never a diagnosis, and always with an end date.

8.2 The University obtains from the student whatever consent the Law requires for the note and informs the
student that it has been recorded.

8.3 The University may switch the medical-note feature off.

## 9. Requests from students and staff

9.1 The University answers requests for access, correction, erasure, restriction and objection. The Processor
forwards any request it receives to the University within [2] working days and does not answer it itself.

9.2 The Processor gives the University what it needs to answer within [3] working days of being asked, so
that the University can meet its legal deadline ([Jordan: 15 working days / Saudi Arabia: 30 days / Egypt: as
the Law sets]).

## 10. Breach

10.1 The Processor notifies the University's contacts in Annex 4 without delay and no later than [12] hours
after becoming aware of a breach or a suspected breach, by telephone and email, with: what happened and when,
the data and number of persons affected as far as known, the measures taken, and a contact person.

10.2 The Processor follows the breach response plan in Annex 6, keeps the evidence, and sends updates at least
every [24] hours until the University closes the incident.

10.3 Notifying the regulator and the persons concerned is the University's decision and duty. The Processor
prepares the facts for those notices within the time the Law sets.

## 11. Assistance, records and audit

11.1 The Processor keeps a record of the processing it carries out for the University and gives a copy on
request.

11.2 The Processor helps the University with impact assessments and with questions from the regulator.

11.3 Once a year, and after any breach, the University or an auditor it appoints may inspect the Processor's
compliance with [15] days' notice. The Processor answers written security questionnaires within [15] days.

## 12. Data protection contacts

Each party names in Annex 4 its data protection officer or, where the Law does not require one, the person
responsible for data protection, and tells the other of any change within [5] working days.

## 13. End of processing

13.1 Within [30] days after the Contract ends, the Processor gives the University an export of its data in a
common format and then erases the data from production. Backups are erased within a further [30] days.

13.2 The Processor confirms the erasure in writing. It keeps nothing except what a law obliges it to keep, and
tells the University what that is.

13.3 During the Contract the Processor applies the retention schedule in Annex 2 and erases individual records
on the University's written instruction within [10] working days.

## 14. Liability

Each party is liable for the damage caused by its own breach of this agreement or of the Law. [Limits as
agreed in the Contract; no limit applies to deliberate breach or to fines imposed on a party for its own
conduct.]

## 15. Law and disputes

This agreement is governed by the law of [country]. The courts of [city] have jurisdiction.

## Annexes

1. Data map (`data-map`). 2. Retention schedule (`retention`). 3. Student notice (`student-notice`).
4. Contacts and persons with access. 5. Sub-processors, storage location and transfer ground.
6. Breach response plan (`breach-plan`).

### Annex 4: contacts

| Role | Name | Telephone (24 h) | Email |
| --- | --- | --- | --- |
| University: data protection officer | [ ] | [ ] | [ ] |
| University: system administrator | [ ] | [ ] | [ ] |
| University: head of exams | [ ] | [ ] | [ ] |
| Processor: responsible person | [ ] | [ ] | [ ] |
| Processor: persons with production access | [ ] | [ ] | [ ] |

### Annex 5: sub-processors

| Sub-processor | Service | Data | Location | Transfer ground |
| --- | --- | --- | --- | --- |
| Supabase | database, API, server function | all data in Annex 1 | Frankfurt, Germany | [ ] |
| Microsoft | sign-in with the university account | sign-in name, display name | Microsoft | the University's own tenant |
| GitHub | hosting of the panel page; encrypted backups | visitor IP address; encrypted backup files | United States | [ ] |
| Hostinger | hosting of the public pages | visitor IP address | [ ] | [ ] |
| Shorebird | delivery of application updates | IP address and application identifier at launch | United States | [ ] |
| Google (Fonts) | fonts of the panel and the verification page, until they are hosted with the page | visitor IP address | Google | [ ] |
| Apple, Google | application stores | what each store collects under its own terms | Apple, Google | not a sub-processor: the student's own relationship |

Signed for the University: [name, title, date]. Signed for the Processor: [name, title, date].
