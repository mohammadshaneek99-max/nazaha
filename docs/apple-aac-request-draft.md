# مسودة طلب إذن القفل الكامل من Apple (جاهزة، ما انبعتت)

الرابط: https://developer.apple.com/contact/request/automatic-assessment-configuration/
(لازم تسجّل دخول بحساب mohammadshaneek99@gmail.com)

| الخانة | الإجابة |
|---|---|
| Does your education app deliver academic assessments to students? | Yes |
| Website | https://mohammadshaneek99-max.github.io/nazaha/privacy.html |
| App Name | Nazaha (نزاهة - امتحانات بلا غش) |
| Platform | iOS |
| Is your app published for download? | No (لو صار على المتجر: Yes + رابط المتجر) |
| Download URL | https://testflight.apple.com/join/4Xjv7eW7 |
| Countries and regions | Jordan (currently TestFlight beta only; first deployment at the Hashemite University). |

## Describe your organization and the academic assessments your app delivers

Nazaha is an exam-integrity app for in-person university exams in Jordan, starting with the Hashemite University. I am an independent developer (Mohammad Shannik) building it with the university.

How it is used: at the exam hall door each student opens Nazaha and starts the exam session. The proctor scans a QR code on the student's phone to check them in and sees every student's status on the proctor's device. During the whole exam the student's phone stays inside Nazaha, which shows only the course, the exam duration and a countdown. When the exam ends, the proctor ends the session (or releases one student) and the phone unlocks. Students who do not use the app hand their phone to the proctor instead.

The exam questions themselves are answered on paper; Nazaha runs the exam session on the student's device (check-in, timer, end-of-exam release), and its only purpose is to protect the integrity of that academic assessment.

Why we need the entitlement: we start an AEAssessmentSession (default configuration) for the exam period so the student cannot switch to other apps or use other features until the proctor ends the exam, and we end the session as soon as the exam ends.

Privacy: Nazaha never reads content on the student's phone; it only records lock status and exit events. Accounts are issued by the institution. Privacy policy: https://mohammadshaneek99-max.github.io/nazaha/privacy.html

## قبل الإرسال
- إذا صار في موافقة رسمية من الجامعة، أضفها للوصف (بتقوّي الطلب كثير).
- إذا التطبيق نزل على المتجر، غيّر "published" لـ Yes وحط رابط المتجر.
