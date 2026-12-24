# App Store Connect: ملف تقديم نزاهة

آخر مراجعة: 25-12-2026، على فرع `integration` (حذف حساب حقيقي، إشعارات للمراقب، دخول بمايكروسوفت أو جوجل أو رمز على البريد الجامعي، عربي وإنجليزي) وعلى إرشادات أبل المحدّثة بتاريخ 16-10-2026. التدقيق ومصادره: `store/approval-audit.md`. كيف نتعامل مع المراجعة والرفض: `store/review-playbook.md`. ترتيب الخطوات وشو لسا واقف: `store/SUBMIT.md`.

> ما بينرفع إشي ولا بينبعت للمراجعة قبل موافقة محمد. هذا الملف للنسخ واللصق فقط.

## 1. App Information

| الخانة | القيمة |
|---|---|
| Name (عربي، 30 حرف) | `نزاهة - مراقبة الامتحانات` |
| Subtitle (عربي، 30 حرف) | `متابعة هاتف الطالب في الاختبار` |
| Name (English (U.K.)) | `Nazaha - Exam Monitoring` |
| Subtitle (English (U.K.)) | `In-hall university proctoring` |
| Primary Language | Arabic |
| Bundle ID | `jo.nazaha` |
| Category | Primary: Education. Secondary: Productivity |
| Content Rights | لا يحتوي محتوى طرف ثالث (No) |
| Age Rating | حسب القسم 4 |
| Privacy Policy URL (عربي) | `https://nazaha.unimate.my/privacy.html` |
| Privacy Policy URL (English) | `https://nazaha.unimate.my/en/privacy.html` |
| License Agreement | Apple's standard EULA |

الاسم القديم «امتحانات بلا غش» وعد ما بيقدر التطبيق يثبته، وأبل بتمنع الادعاءات اللي ما بتنثبت (2.3.7). الاسم الجديد بيوصف اللي بيعمله التطبيق.

## 2. Pricing and Availability

- Price: Free. بدون مشتريات داخل التطبيق (الجامعة بتدفع بعقد خارج التطبيق).
- Availability: **الأردن فقط** بالبداية. السعودية والإمارات ومصر بينضافوا لما يصير في جامعة هناك.
- **لا تختار China mainland أبداً:** التطبيق بيستخدم CallKit ليعرف إنه في مكالمة، وأبل ما بتقبله هناك.
- Distribution: بعد التقديم مباشرة ابعت طلب «Unlisted App» من `https://developer.apple.com/contact/request/unlisted-app/`. التطبيق بيضل على المتجر، بس بيوصله بس اللي معه الرابط. أبل بتذكر «طلاب التعليم العالي» كجمهور مناسب لهذا النوع.

## 3. صفحة النسخة 1.0

### Promotional Text (170 حرف)

عربي:
```
من مسح رمز الطالب عند باب القاعة حتى نهاية الامتحان، يعرف المراقب فوراً إذا خرج الطالب من التطبيق أو فتح قفل جواله. للجامعات المشتركة.
```

English:
```
From the scan at the hall door until the exam ends, the proctor is told at once when a student leaves the app or unlocks the phone. For member universities.
```

### Description

عربي:
```
نزاهة يساعد الجامعات على ضبط استخدام الجوال في الامتحانات الورقية داخل القاعة.

كيف يعمل
عند باب القاعة يعرض الطالب رمزه، ويمسحه المراقب بجواله. من تلك اللحظة حتى نهاية الامتحان يبقى نزاهة مفتوحاً على جوال الطالب والشاشة مطفأة. إذا خرج الطالب من التطبيق أو فتح قفل جواله، يظهر ذلك عند المراقب فوراً.

نزاهة على آيفون يراقب ويبلّغ. لا يقفل الجوال ولا يمنع أي تطبيق.

للمراقب
• قائمة حيّة بحالة كل طالب: داخل نزاهة، خرج من التطبيق، فتح القفل، انقطع الاتصال.
• إشعار يصل المراقب عند كل تنبيه، حتى لو كان جواله مقفلاً.
• كاشف الأجهزة: يعرض أجهزة البلوتوث النشطة القريبة ويساعد على تحديد مكانها.
• تسجيل الطالب الذي لا يحمل جوالاً.
• بعد كل تنبيه القرار للمراقب: عذر أو مخالفة.

للطالب
• شاشة واحدة: اسم المادة والوقت المتبقي.
• شاشة توضّح ما يراه المراقب وما لا يراه، قبل أي إذن.
• سجل امتحاناته، وحق الاعتراض على أي مخالفة.

الخصوصية
نزاهة لا يقرأ الصور ولا الرسائل ولا أي محتوى على الجوال، ولا يسجّل صوتاً أو صورة، ولا يحدد الموقع. من المسح حتى نهاية الامتحان فقط يسجّل: الخروج من التطبيق، فتح القفل، حالة الشاشة، نسبة البطارية، رفع الجوال عن الطاولة، وأن مكالمة أُجيبت (بلا رقم).

الحسابات
الدخول بحساب الجامعة فقط: حساب مايكروسوفت أو جوجل الذي أعطتك إياه جامعتك، أو رمز يصل بريدك الجامعي. إذا لم تكن جامعتك مشتركة فلن تستطيع الدخول. تستطيع حذف حسابك من القائمة داخل التطبيق في أي وقت.

اللغة
العربية والإنجليزية، وتغيّرها من القائمة.
```

English:
```
Nazaha helps universities keep phones out of in-person, paper exams.

How it works
At the hall door the student shows a code and the proctor scans it. From that moment until the exam ends, Nazaha stays open on the student's phone with the screen off. If the student leaves the app or unlocks the phone, the proctor sees it right away.

On iPhone, Nazaha monitors and reports. It does not lock the phone or block any app.

For proctors
• A live list with each student's status: in Nazaha, left the app, phone unlocked, connection lost.
• A notification for each alert, even when the proctor's phone is locked.
• Device finder: lists active Bluetooth devices nearby and helps locate them.
• A way to record a student who has no phone.
• After each alert the proctor decides: excused or violation.

For students
• One screen with the course name and the time left.
• A screen that explains what the proctor can and cannot see, shown before any permission.
• Their exam record, and the right to appeal a violation.

Privacy
Nazaha does not read photos, messages or any content on the phone, does not record audio or video, and does not use location. Only from the scan until the exam ends it records: leaving the app, unlocking the phone, screen state, battery level, the phone being lifted from the desk, and that a call was answered (never the number).

Accounts
Sign-in is with a university account only: the Microsoft or Google account your university gave you, or a code sent to your university email. If your university has not joined, you cannot sign in. You can delete your account from the menu at any time.

Language
Arabic and English. Change it from the menu.
```

### Keywords

شرح كل كلمة، ومصادر القواعد، ونسخة English (U.S.): `store/keywords.md`. الإنجليزي بينضاف كـ **English (U.K.)**: هي اللغة اللي بيعرضها متجر الأردن والسعودية والإمارات ومصر مع العربي.

عربي، النسخة أ (99 حرف من 100):
```
امتحان,اختبارات,مراقب,ملاحظ,جامعة,جامعه,كلية,الغش,قاعة,لجنة,طلاب,جوال,موبايل,اكاديمية,أكاديمية,حضور
```

عربي، النسخة ب (98 بايت من 100). بس إذا الخانة رفضت النسخة أ لأنها بتعدّ بالبايت:
```
امتحان,اختبارات,مراقب,ملاحظ,جامعة,الغش,قاعة,لجنة,طلاب
```

English (U.K.) (98 من 100):
```
invigilator,integrity,academic,cheating,student,test,college,campus,paper,phone,midterm,assessment
```

ممنوع ترجع كلمة «قفل» أو `lock`: نسخة الآيفون ما بتقفل.

### URLs

| الخانة | عربي | English |
|---|---|---|
| Support URL | `https://nazaha.unimate.my/support.html` | `https://nazaha.unimate.my/en/support.html` |
| Marketing URL | `https://nazaha.unimate.my/` | `https://nazaha.unimate.my/en/` |

رابط حذف الحساب (بينذكر بملاحظات المراجعة وبصفحة الدعم): `https://nazaha.unimate.my/delete-account.html`.

الصفحات كلها جاهزة بمجلد `site/` بالمستودع، وبتشتغل الروابط بس بعد ما ينرفع الموقع الجديد على `nazaha.unimate.my`. أبل بترفض رابط دعم ما بيفتح أو ما فيه وسيلة تواصل حقيقية.

### Copyright و Version

- Copyright: `2026 Mohammad Shannik` (أو اسم الشركة إذا تسجّلت قبل التقديم).
- Version: `1.0.0`. Release: Manually release this version.

## 4. Age Rating

كل الأسئلة: **None / No**. بالتفصيل:

| القسم | الجواب |
|---|---|
| In-App Controls: Parental Controls, Age Assurance | No |
| Capabilities: Unrestricted Web Access, User-Generated Content, Social Media, Messaging and Chat, Shared Location, Advertising | No لكل واحد |
| Mature Themes, Sexuality or Nudity, Violence | None |
| Medical or Wellness: Medical or Treatment Information, Health or Wellness Topics | None (ملاحظة العذر الطبي بيانات إدارية، مش محتوى طبي) |
| Chance-Based Activities | No |
| Age Categories and Override | Not Applicable |

النتيجة المتوقعة 4+. لا تختار «Made for Kids»: بعض طلاب السنة الأولى عمرهم 17، بس التطبيق مش موجّه للأطفال، وفئة الأطفال قواعدها ثانية وما بتنلغى بعد الموافقة.

## 5. App Privacy

«Do you or your third-party partners collect data from this app?» **Yes**.

| Data type (اسم أبل) | بنجمعه | شو هو فعلياً | Linked to user | Tracking | Purpose |
|---|---|---|---|---|---|
| Contact Info › Name | نعم | الاسم من الجامعة أو من حساب مايكروسوفت أو جوجل الجامعي | Yes | No | App Functionality |
| Contact Info › Email Address | نعم | البريد الجامعي | Yes | No | App Functionality |
| Health & Fitness › Health | نعم | ملاحظة العذر الطبي اللي بتكتبها الجامعة من اللوحة وبتنعرض للمراقب | Yes | No | App Functionality |
| Identifiers › User ID | نعم | الرقم الجامعي ورقم الحساب | Yes | No | App Functionality |
| Identifiers › Device ID | نعم | رقم داخلي للجهاز بيصدره السيرفر، مع الطراز ونسخة النظام، ورمز الإشعارات لجوال المراقب | Yes | No | App Functionality |
| Usage Data › Product Interaction | نعم | الخروج من التطبيق والرجوع له | Yes | No | App Functionality |
| Usage Data › Other Usage Data | نعم | حالة الشاشة، فتح القفل، رفع الجوال، إنه في مكالمة، إعادة التشغيل | Yes | No | App Functionality |
| User Content › Other User Content | نعم | نص الاعتراض، واسم المادة والقاعة ورقم المقعد اللي بيكتبهم المراقب | Yes | No | App Functionality |
| Diagnostics › Other Diagnostic Data | نعم | نسبة البطارية، ورموز أخطاء الدخول | Yes | No | App Functionality |
| Other Data › Other Data Types | نعم | نتيجة تفتيش الطالب: عدد الأجهزة القريبة جداً وقوة إشارتها وقراءة المغناطيسية | Yes | No | App Functionality |
| Location, Contacts, Photos or Videos, Audio Data, Browsing History, Search History, Purchases, Financial Info, Sensitive Info, Crash Data, Performance Data, Advertising Data | لا | | | | |

- Tracking: **No**. ما في إعلانات ولا أي SDK تحليلات.
- الكاميرا بتمسح الرمز على الجهاز وما بتنرسل صورة، فما بتنحسب «جمع».
- إشارات البلوتوث لأجهزة الناس بتضل على جوال المراقب، فما بتنحسب «جمع».
- الإشعارات بتوصل عن طريق أبل (APNs). نص الإشعار فيه نوع التنبيه ورقم المقعد واسم الامتحان بس، بدون اسم الطالب.

ملف `PrivacyInfo.xcprivacy` داخل التطبيق فيه نفس الأنواع العشرة، فالجدول والملف متطابقين.

**بيضل مفتوح قبل التقديم** (خارج هذا الملف):
1. حذف الحساب صار حقيقي بالكود (الهجرة 053: هوية الدخول بتنمسح وما بترجع)، بس 053 مش منزّلة على السيرفر لسا. قبل التنزيل، المراجع بيجرّب الحذف القديم.
2. البريد مكتوب بشكلين بالمستودع (`mohammadshaneek0@` و`mohammadshaneek99@`): لازم بريد واحد شغّال بكل مكان.

## 6. Export Compliance

- النسخة فيها `ITSAppUsesNonExemptEncryption = NO`، فالموقع ما بيسأل.
- إذا سأل: «Does your app use encryption?» **Yes**، ثم «only uses encryption that's exempt» (HTTPS من النظام فقط، بدون تشفير خاص).
- أبل بتنبّه إنه التطبيقات اللي بتستخدم تشفير معفى ممكن يلزمها تقرير سنوي للحكومة الأمريكية. قرار قانوني مش تقني.

## 7. App Review Information

| الخانة | القيمة |
|---|---|
| Sign-in required | **مع علامة**، واسم المستخدم وكلمة السر لحساب المراقب التجريبي اللي بتعمله إنت بجامعة التجربة (القرار 1 بـ`SUBMIT.md`). حساب الطالب التجريبي بينكتب بالملاحظات مكان `[STUDENT LOGIN]`. إذا قررت بدون حسابات: بدون علامة، واحذف فقرة TYPED ACCOUNTS من الملاحظات |
| Contact First/Last name | Mohammad Shannik |
| Contact phone | رقم المالك بصيغة دولية تبدأ بـ `+962` |
| Contact email | نفس بريد صفحة الدعم |
| Attachment | فيديو التجربة على جوالين، أو رابطه بالملاحظات |

### Notes (انسخها كما هي، أقل من 4000 بايت)

قبل اللصق: بدّل `[STUDENT LOGIN]` باسم المستخدم وكلمة السر لحساب الطالب التجريبي. لا تكتبهم بهذا الملف ولا بالمستودع.

```
Nazaha is an exam-integrity app sold to universities. Students sit a paper exam in a hall. The app monitors the student's own phone from the QR check-in at the door until the exam ends, and the proctor sees a live list on a second phone. Universities pay per student by contract outside the app: no in-app purchases, no ads. iPhone only, iOS 16+. Arabic and English (menu > Language). Intended for unlisted distribution; the request form is being sent today.

TYPED ACCOUNTS
Proctor: the credentials in the sign-in fields above. Student: [STUDENT LOGIN]. On the login screen choose "Sign in with university number". Both belong to a separate demo university on our live server.

REVIEW BUTTONS (same result, no typing)
Under "Quick demo" on the login screen, "As a proctor" and "As a student" each create a fresh full-function account in the demo university. We switch them on from our server for review and for demonstrations to universities.

ONE DEVICE
1. As proctor: "New session", keep the 40 simulated students ("bots"), "Open session", "Start the exam".
2. The live list shows statuses and alerts. Tap a student to decide on an alert.
3. The radar icon opens the device finder (nearby Bluetooth devices).
4. "End the exam" shows the decisions screen.

TWO DEVICES (also in the attached video)
1. Device A: proctor, new session without bots.
2. Device B: student. A QR code appears.
3. On A tap "Scan a student", scan B, start the exam.
4. On B leave the app or lock and unlock: A shows the alert within seconds, and gets a notification if A is locked.
5. End the exam on A. B returns to normal.

WHAT IT DOES AND DOES NOT DO
It monitors and reports. It does not lock the device or block apps. It reports: leaving the app, unlocking, screen state, battery level, the phone being lifted (accelerometer), and that a call was answered (CXCallObserver, never the number). It cannot see which app was opened and reads no content. Before any permission prompt the student sees a screen listing what is and is not seen, and the exam screen says that leaving or unlocking is shown to the proctor (2.5.14).

BACKGROUND MODES
bluetooth-peripheral and bluetooth-central only. During an exam the student's phone publishes one Bluetooth LE service with one readable value (number inside the session, battery, in-app and unlocked flags). The proctor's phone reads it every four seconds from the students of its own session, so presence is known without internet. It starts at the scan and stops when the exam ends.

NOTIFICATIONS (4.5.4)
Proctors get a push for hall alerts (kind, seat, exam name; never a student's name). Students get local notifications only. Nothing depends on allowing notifications. No marketing.

SIGN-IN (4.8)
Education app that requires an existing education account: the university's Microsoft or Google Workspace account, or a code sent to the university email. A student's Nazaha account is created at the first such sign-in.

ACCOUNT DELETION (5.1.1(v))
Menu > "Delete account", in every role. It permanently removes the email, password, phone link, sign-in sessions and medical note; a later sign-in does not bring the account back. If the student sat an exam, the university keeps the name, university number and exam record, marked "deleted account", as its official exam record; the app says so before the user confirms. Web: https://nazaha.unimate.my/en/delete-account.html

OTHER
- The medical note (Health in App Privacy) is typed by the university in its web panel; the app only shows it to that exam's proctor.
- The binary links FamilyControls, DeviceActivity, ManagedSettings and AutomaticAssessmentConfiguration for a future device-lock option. That code cannot run: this build has none of those entitlements and no screen reaches it.
- Shorebird code push is used only for bug fixes in Dart code, never to add or change features.
```

الملاحظات مكتوبة لنسخة هذا الفرع (بلوتوث بالخلفية، إشعارات، ثلاث طرق دخول، حذف حقيقي). النسخة 35 القديمة ما بتنبعت للمراجعة. أسماء الأزرار بالإنجليزي لأنه جوال المراجع إنجليزي والتطبيق بيتبع لغة الجوال؛ قبل اللصق طابقها مع الشاشة على جوالك وهو بالإنجليزي.

## 8. Screenshots

المطلوب من أبل اليوم (صفحة Screenshot specifications): صورة واحدة على الأقل لآيفون Dynamic Island المتوسط، ومن 1 لـ10 صور لكل حجم، بصيغة PNG أو JPEG **بدون قناة شفافية**. التطبيق آيفون فقط (`TARGETED_DEVICE_FAMILY = 1`)، فصور الآيباد مش مطلوبة.

| الحجم بأبل | المقاس | المجلد |
|---|---|---|
| iPhone with Dynamic Island (large) | 1320 × 2868 | `store/<لغة>/1320x2868/` |
| iPhone with Dynamic Island (medium) | 1179 × 2556 | `store/<لغة>/1179x2556/` |

الصور بتنولد من `app/test/store_screens_test.dart` وبتنزل على فرع `screenshots` بمجلد `store/` (عربي `ar` وإنجليزي `en`، 6 صور لكل حجم، 24 صورة). شاشات حقيقية من التطبيق، فوقها سطر عنوان، RGB بدون شفافية، جاهزة للرفع.

الترتيب (أول صورة هي اللي بتبين بالبحث، وأبل بتطلب الصور «والتطبيق شغّال» مش شاشة الدخول):

| # | الملف | الشاشة | العنوان بالعربي | English caption |
|---|---|---|---|---|
| 1 | `1_live` | قائمة المراقب الحيّة | المراقب يرى حالة كل طالب لحظة بلحظة | The proctor sees every student as it happens |
| 2 | `2_exam` | شاشة الطالب وقت الامتحان | شاشة واحدة للطالب: المادة والوقت المتبقي | One screen for the student: course and time left |
| 3 | `3_check_in` | رمز الطالب | الدخول من باب القاعة بمسح رمز الطالب | Check-in at the hall door with one scan |
| 4 | `4_nearby_devices` | كاشف الأجهزة | كاشف الأجهزة القريبة داخل القاعة | Finds active devices near the seats |
| 5 | `5_what_is_seen` | شو بينشاف وشو لا | الطالب يعرف ما يُرى وما لا يُرى | Students are told what is seen and what is not |
| 6 | `6_decisions` | نهاية الامتحان والقرارات | التطبيق ينبّه والقرار للمراقب | The app alerts. The proctor decides |

صور الفحص القديمة (`1_login` … `15_scan_failed`) ما بتنرفع كما هي: فيها قناة شفافية، ومقاس واحد، وبعضها شاشة دخول أو كاميرا فاضية أو اسم جوال أندرويد (ممنوع بـ2.3.10).

App Preview (فيديو): اختياري، مش مطلوب.

## 9. قبل التقديم

الشروط وترتيبها وشو لسا واقف بملف واحد: `store/SUBMIT.md`.

بيضل خطر حتى لما كل إشي يجهز (التفاصيل بـ`approval-audit.md`):
- أزرار التجربة: أبل بتطلب حساب تجريبي، و«وضع التجربة» بده موافقتها المسبقة (2.1). عشان هيك الملاحظات بتبدأ بحسابين مكتوبين.
- كود القفل النايم جوّا النسخة (2.5.19): مصرّح عنه بالملاحظات، والحل الأقوى إنه ينشال من نسخة المتجر.
- اسم الطالب ورقمه وسجل امتحاناته بيضلوا عند الجامعة بعد الحذف (5.1.1(v)): مكتوب للطالب قبل ما يأكد، وممكن أبل تسأل عن السبب القانوني.
- الاسم القانوني على حساب المطوّر (5.1.1(ix)).

## 10. ترتيب الكبسات يوم التقديم

1. لوحة المالك: شغّل زر التجربة.
2. App Information: القسم 1 و4.
3. App Privacy: القسم 5، ثم Publish.
4. Pricing and Availability: القسم 2.
5. صفحة النسخة: القسم 3، وارفع صور القسم 8، واختار النسخة (Build).
6. App Review Information: القسم 7.
7. Add for Review ثم Submit.
8. نفس اليوم: طلب Unlisted App.
9. لا تطفّي زر التجربة ولا تغيّر السيرفر لحد ما يوصل الرد. المتوسط حسب أبل: 90% من الطلبات خلال 48 ساعة.
