# App Store Connect — نزاهة

## معلومات التطبيق
- **الاسم:** نزاهة - امتحانات بلا غش
- **العنوان الفرعي (Subtitle):** مراقبة الجوال وقت الامتحان
- **التصنيف:** Education (ثانوي: Utilities)
- **العمر:** 4+
- **رابط الخصوصية:** https://mohammadshaneek99-max.github.io/nazaha/privacy.html
- **رابط الدعم:** https://mohammadshaneek99-max.github.io/nazaha/privacy.html
- **البريد:** mohammadshaneek0@gmail.com

## الوصف (عربي)
نزاهة بتحمي امتحانات الجامعة من الغش بالجوال.

على باب القاعة، المراقب بيمسح رمز الطالب، وجوال الطالب بيضل على نزاهة طول الامتحان. إذا طلع من التطبيق، المراقب بيشوف فوراً.

للمراقب:
• شاشة حيّة بحالة كل طالب: داخل نزاهة، طلع من التطبيق، طفى جواله، انقطع.
• كاشف الأجهزة: بيعرض أجهزة البلوتوث الشغّالة بالقاعة وبيساعد تلاقي الجهاز المخبّى.
• فحص الطالب عند الدخول.
• إنهاء الامتحان لكل الطلاب بكبسة.

للطالب:
• شاشة بسيطة فيها اسم المادة والوقت المتبقي.
• بدون أي إعدادات: بس اعرض رمزك للمراقب.

الخصوصية: نزاهة ما بتقرأ صورك ولا رسائلك ولا أي محتوى على جوالك. من وقت المسح لنهاية الامتحان بتسجّل بس: الخروج من التطبيق، فتح الشاشة، البطارية، رفع الجوال، وإنه في مكالمة (بدون الرقم).

الحسابات بتصدرها الجامعة.

## Description (English)
Nazaha protects in-person university exams from phone-based cheating.

At the hall door the proctor scans the student's code, and the student's phone stays inside Nazaha for the whole exam. If the student tries to leave, the proctor sees it immediately.

For proctors: a live view of every student's status, a Bluetooth device scanner that helps locate hidden active devices, entry checks, and one tap to end the exam and release all phones.

For students: a simple screen with the course and the remaining time. The phone is released automatically when the exam ends.

Privacy: Nazaha never reads your photos, messages or any content on your phone. From check-in to the end of the exam it records only: leaving the app, unlocking the screen, battery level, lifting the phone, and that a call was connected (never the number). Accounts are issued by the institution.

## الكلمات المفتاحية (Keywords)
امتحان,غش,جامعة,مراقب,قفل,نزاهة,exam,proctor,university,lock

## ملاحظات للمراجع (App Review Information → Notes)
(قبل الإرسال: شغّل زر التجربة من لوحة المالك، وخلّيه شغّال لحد ما تخلص المراجعة.)

Sign-in is not required for review. On the login screen tap «تجربة سريعة» (Quick demo):
- «كدكتور» opens the proctor demo (start a session, scan, live view, device scanner).
- «كطالب» opens the student demo (QR code, then the exam screen).

To test the full flow you need two devices: open the proctor demo on one, tap «مسح طالب», and scan the QR code shown on the student demo on the other.

On iPhone there is no setup for the student. From check-in until the exam ends, the app reports to the proctor: leaving the app, unlocking the screen, battery level, the phone being lifted (accelerometer), and that a call was connected (CXCallObserver, no numbers). Nazaha does not read any content on the device and cannot see which app the student opened.

Background behaviour: the app declares two background modes, `bluetooth-peripheral` and `bluetooth-central`, and no others (no audio, location or VoIP). During an exam the student's phone publishes one Bluetooth LE service with a single readable value: the student's number inside the session, the battery level, and whether Nazaha is in front and the phone is unlocked. The proctor's phone, in the same hall, connects to the students of its own session and reads that value every four seconds. This is how the proctor's phone knows that each student's phone is present and in exam mode even without internet, and each read lets the student's app report "left the app" or "phone unlocked" while its screen is off. The link starts when the proctor scans the student's code at the door and stops when the exam ends or the proctor releases the student; outside an exam the app does nothing in the background. When the proctor's phone is out of range, iOS suspends the student's app as usual and the proctor's list shows that the phone went quiet. To see it with the two demo devices: after the scan, lock the student phone, then unlock it and open another app; the proctor's phone shows the alert. The privacy policy describes the link.

Accounts in production are issued by the institution (Hashemite University, Jordan).

## App Privacy (أسئلة الخصوصية)
| نوع البيانات | بنجمعه؟ | مربوط بالهوية؟ | للتتبع؟ | الغرض |
|---|---|---|---|---|
| الاسم + الرقم الجامعي (Name, User ID) | نعم | نعم | لا | App Functionality |
| معرّف الجهاز (Device ID) | نعم | نعم | لا | App Functionality, Security |
| بيانات الاستخدام: أحداث الامتحان (Product Interaction) | نعم | نعم | لا | App Functionality |
| البريد الجامعي (Email Address) | نعم | نعم | لا | App Functionality |
| العذر الطبي اللي بتسجّله الجامعة (Health) | نعم | نعم | لا | App Functionality |
| البطارية وأخطاء الدخول (Other Diagnostic Data) | نعم | نعم | لا | App Functionality |
| الموقع، جهات الاتصال، الصور، الرسائل | لا | | | |

- Tracking: **No**.

## Export Compliance
- Uses encryption: **Yes, exempt** (HTTPS فقط) ← `ITSAppUsesNonExemptEncryption = NO`.
