# Account deletion: the exact wording

Text for the app, the privacy policy and the web deletion page. It describes what migration
`053_account_deletion.sql` does; change the two together or not at all.

## What happens (the facts the wording rests on)

| | Student who sat at least one exam | Student who registered himself and never sat an exam | Proctor, admin, dean |
| --- | --- | --- | --- |
| Deleted at once | sign-in email address, password and activation codes, phone link and phone details, every sign-in session, the sign-in log, the medical note | everything, including name and number | password and activation codes, two-step secret, phone link, every sign-in session, the sign-in log |
| Kept by the university | name, university number, faculty, past exams and what was recorded in them (alerts, violations, decisions, appeals, evidence), marked "deleted account" | nothing | name and work email on the university's staff list, disabled |
| Signing in again | a new, empty account if the university lets students register themselves or lists the student again; otherwise refused. The old record is never reopened and past exams do not appear in the new account | a new account | refused until an administrator adds the person again |

Also true and worth knowing: deletion is refused during a running or open exam; encrypted backups have no fixed
period today (the retention schedule proposes 30 days); the counter that limits sign-in code requests (a hash of the address and the IP) expires
within one day; the exam record is erased only by the university.

## 1. In-app dialog

Arabic

- Title: `حذف الحساب`
- Body: `يُحذف حسابك نهائياً: بريدك، وكلمة المرور، وربط هاتفك، وجلسات الدخول، والملاحظة الطبية. إذا دخلت امتحاناً تحتفظ جامعتك باسمك ورقمك وسجل امتحاناتك، وعليه علامة «حساب محذوف». لا يمكن التراجع.`
- Confirm button: `حذف الحساب نهائياً`
- Cancel button: `إلغاء`
- Staff body (proctor, admin, dean): `تُحذف بيانات دخولك وربط هاتفك نهائياً. يبقى اسمك وبريدك الوظيفي في قائمة موظفي الجامعة، ولا يمكن الدخول بهما حتى يضيفك مدير النظام من جديد.`

English

- Title: `Delete account`
- Body: `Your account is deleted for good: your email, password, phone link, sign-in sessions and medical note. If you sat an exam, your university keeps your name, number and exam record, marked "deleted account". This cannot be undone.`
- Confirm button: `Delete account for good`
- Cancel button: `Cancel`
- Staff body: `Your sign-in data and phone link are deleted for good. Your name and work email stay on the university's staff list and cannot be used to sign in until an administrator adds you again.`

## 2. Result and error messages

| Case | Arabic | English |
| --- | --- | --- |
| Deleted | `حُذف حسابك. سجل امتحاناتك السابقة، إن وُجد، يبقى لدى جامعتك.` | `Your account was deleted. Your past exam record, if any, stays with your university.` |
| `NZ_IN_EXAM` | `لا يمكن حذف الحساب أثناء الامتحان. أعد المحاولة بعد انتهائه.` | `You cannot delete your account during an exam. Try again when it ends.` |
| No connection | `تعذّر الحذف. تحقق من الإنترنت ثم أعد المحاولة.` | `The account was not deleted. Check your connection and try again.` |
| `NZ_NOT_ENROLLED` on a later sign-in | `لا يوجد حساب بهذا البريد. راجع عمادة القبول والتسجيل في جامعتك لإضافتك.` | `There is no account for this address. Ask your university's admissions and registration office to add you.` |

## 3. Privacy policy paragraph

These are the paragraphs now in `docs/privacy.html#delete` and `docs/privacy.en.html#delete`.

Arabic

> **حذف الحساب من داخل التطبيق** (القائمة ثم «حذف الحساب»): يُحذف حسابك في التطبيق فوراً ونهائياً: بريدك الذي
> تدخل به، وكلمة المرور ورموز التفعيل، وربط هاتفك وتفاصيله، وكل جلسات الدخول وسجل الدخول، والملاحظة الطبية.
> وإذا سجّلت بنفسك ولم تدخل أي امتحان فلا يبقى عنك شيء. أما إذا دخلت امتحاناً فتحتفظ جامعتك بسجلّها الامتحاني:
> اسمك ورقمك الجامعي وكليتك وامتحاناتك السابقة وما سُجّل فيها من مخالفات وقرارات واعتراضات وأدلة، وعليه علامة
> «حساب محذوف»، ولا يمكن الدخول به. الدخول مرة أخرى لا يعيد الحساب القديم؛ يُنشأ حساب جديد فارغ إذا كانت جامعتك
> تسمح بذلك أو أضافتك من جديد. لا يمكن الحذف أثناء امتحان جارٍ. قد تبقى نسخة مشفّرة في النسخ الاحتياطية إلى أن
> تُستبدل. لحذف السجل الامتحاني نفسه قدّم طلباً إلى عمادة القبول والتسجيل في جامعتك.

English

> **Deleting your account in the app** (menu, then "Delete account"): your app account is deleted at once and
> for good: the email address you sign in with, the password and activation codes, the link to your phone and
> its details, every sign-in session and the sign-in log, and the medical note. If you registered yourself and
> never sat an exam, nothing about you is kept. If you sat an exam, your university keeps its exam record:
> your name, university number, faculty, your past exams and the violations, decisions, appeals and evidence
> recorded in them, marked "deleted account"; nobody can sign in with it. Signing in again does not bring the
> old account back; a new, empty account is created if your university allows it or lists you again. An
> account cannot be deleted during a running exam. An encrypted copy may remain in backups until they are replaced.
> To have the exam record itself erased, send a request to the admissions and registration office of your
> university.

## 4. Web deletion page (the link Google Play asks for)

Arabic

> # حذف حسابك في نزاهة
>
> **من التطبيق (الطريقة المعتمدة):** افتح نزاهة، ثم القائمة، ثم «حذف الحساب»، ثم «حذف الحساب نهائياً».
> يتم الحذف فوراً.
>
> **إذا لم تستطع فتح التطبيق:** اطلب الحذف من عمادة القبول والتسجيل في جامعتك، أو راسلنا من بريدك الجامعي
> على [بريد الدعم] واكتب اسم جامعتك ورقمك الجامعي. نحوّل الطلب إلى جامعتك ويُنفَّذ خلال 30 يوماً.
>
> **ما الذي يُحذف:** بريدك الذي تدخل به، كلمة المرور ورموز التفعيل، ربط هاتفك وتفاصيله، جلسات الدخول وسجل
> الدخول، والملاحظة الطبية. وإذا لم تدخل أي امتحان وكنت قد سجّلت بنفسك يُحذف كل شيء.
>
> **ما الذي تحتفظ به جامعتك:** إذا دخلت امتحاناً، يبقى لدى جامعتك اسمك ورقمك الجامعي وكليتك وامتحاناتك
> السابقة وما سُجّل فيها (مخالفات، قرارات، اعتراضات، أدلة) لأنه سجلها الرسمي حسب تعليمات الامتحانات. يظهر
> عليه «حساب محذوف» ولا يمكن الدخول به. جامعتك هي التي تحدد مدة حفظه، ولك أن تطلب منها حذفه.
>
> **النسخ الاحتياطية:** مشفّرة، وقد تبقى فيها نسخة إلى أن تُستبدل.

English

> # Delete your Nazaha account
>
> **In the app (the standard way):** open Nazaha, then the menu, then "Delete account", then "Delete account
> for good". The account is deleted at once.
>
> **If you cannot open the app:** ask the admissions and registration office of your university, or write to
> us from your university address at [support address] with your university's name and your university
> number. We pass the request to your university and it is carried out within 30 days.
>
> **What is deleted:** the email address you sign in with, the password and activation codes, the link to
> your phone and its details, sign-in sessions and the sign-in log, and the medical note. If you registered
> yourself and never sat an exam, everything is deleted.
>
> **What your university keeps:** if you sat an exam, your university keeps your name, university number,
> faculty, and your past exams with what was recorded in them (violations, decisions, appeals, evidence),
> because it is its official record under the exam instructions. It is marked "deleted account" and cannot be
> used to sign in. Your university sets how long it is kept, and you may ask it to erase the record.
>
> **Backups:** encrypted; a copy may remain in them until they are replaced.

## Open points before this text ships

- `[support address]` and the 30-day handling time for requests by email are the owner's to confirm.
- Backups have no fixed period today. Once they are kept for 30 days only, replace "until they are replaced"
  with "for up to 30 days" (Arabic: «حتى 30 يوماً»).
- The staff dialog text needs the app to know the role; if one text must serve both, use the student body
  and add the staff sentence after it.
