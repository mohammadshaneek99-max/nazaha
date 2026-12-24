# App Store Connect: ملف تقديم نزاهة

آخر مراجعة: 25-12-2026، على إرشادات أبل المحدّثة بتاريخ 16-10-2026. التدقيق ومصادره: `store/app-store-audit.md`. ترتيب الخطوات وشو لسا واقف: `store/SUBMIT.md`.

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
الدخول بحساب الجامعة فقط. لا يوجد تسجيل حساب جديد من التطبيق. إذا لم تكن جامعتك مشتركة فلن تستطيع الدخول.
```

English:
```
Nazaha helps universities keep phones out of in-person, paper exams.

How it works
At the hall door the student shows a code and the proctor scans it. From that moment until the exam ends, Nazaha stays open on the student's phone with the screen off. If the student leaves the app or unlocks the phone, the proctor sees it right away.

On iPhone, Nazaha monitors and reports. It does not lock the phone or block any app.

For proctors
• A live list with each student's status: in Nazaha, left the app, phone unlocked, connection lost.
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
Sign-in is with a university account only. There is no sign-up in the app. If your university has not joined, you cannot sign in.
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
| Contact Info › Name | نعم | الاسم من الجامعة أو من حساب مايكروسوفت | Yes | No | App Functionality |
| Contact Info › Email Address | نعم | البريد الجامعي | Yes | No | App Functionality |
| Health & Fitness › Health | نعم | ملاحظة العذر الطبي اللي بتكتبها الجامعة من اللوحة وبتنعرض للمراقب | Yes | No | App Functionality |
| Identifiers › User ID | نعم | الرقم الجامعي ورقم الحساب | Yes | No | App Functionality |
| Identifiers › Device ID | نعم | رقم داخلي للجهاز بيصدره السيرفر، مع الطراز ونسخة النظام | Yes | No | App Functionality |
| Usage Data › Product Interaction | نعم | الخروج من التطبيق والرجوع له | Yes | No | App Functionality |
| Usage Data › Other Usage Data | نعم | حالة الشاشة، فتح القفل، رفع الجوال، إنه في مكالمة، إعادة التشغيل | Yes | No | App Functionality |
| User Content › Other User Content | نعم | نص الاعتراض، واسم المادة والقاعة ورقم المقعد اللي بيكتبهم المراقب | Yes | No | App Functionality |
| Diagnostics › Other Diagnostic Data | نعم | نسبة البطارية، ورموز أخطاء الدخول | Yes | No | App Functionality |
| Other Data › Other Data Types | نعم | نتيجة تفتيش الطالب: عدد الأجهزة القريبة جداً وقوة إشارتها وقراءة المغناطيسية | Yes | No | App Functionality |
| Location, Contacts, Photos or Videos, Audio Data, Browsing History, Search History, Purchases, Financial Info, Sensitive Info, Crash Data, Performance Data, Advertising Data | لا | | | | |

- Tracking: **No**. ما في إعلانات ولا أي SDK تحليلات.
- الكاميرا بتمسح الرمز على الجهاز وما بتنرسل صورة، فما بتنحسب «جمع».
- إشارات البلوتوث لأجهزة الناس بتضل على جوال المراقب، فما بتنحسب «جمع».

ملف `PrivacyInfo.xcprivacy` داخل التطبيق فيه نفس الأنواع العشرة، فالجدول والملف متطابقين.

**بيضل مفتوح قبل التقديم** (خارج هذا الملف):
1. «حذف الحساب»: السيرفر بيخلّي الاسم والرقم والبريد لدى الجامعة، والدخول بحساب الجامعة بعد الحذف بيرجّع الحساب (الهجرات 046 و047). مكتوب بصراحة بالسياسة وبصفحة الحذف، بس هو أضعف نقطة قدام أبل.
2. ثابت `privacyUrl` بالتطبيق (`app/lib/config.dart`) لسا بيأشر على GitHub.
3. البريد مكتوب بشكلين بالمستودع (`mohammadshaneek0@` و`mohammadshaneek99@`): لازم بريد واحد شغّال بكل مكان.

## 6. Export Compliance

- النسخة فيها `ITSAppUsesNonExemptEncryption = NO`، فالموقع ما بيسأل.
- إذا سأل: «Does your app use encryption?» **Yes**، ثم «only uses encryption that's exempt» (HTTPS من النظام فقط، بدون تشفير خاص).
- أبل بتنبّه إنه التطبيقات اللي بتستخدم تشفير معفى ممكن يلزمها تقرير سنوي للحكومة الأمريكية. قرار قانوني مش تقني.

## 7. App Review Information

| الخانة | القيمة |
|---|---|
| Sign-in required | **بدون علامة** (التجربة بدون حساب، والشرح بالملاحظات) |
| Contact First/Last name | Mohammad Shannik |
| Contact phone | رقم المالك بصيغة دولية تبدأ بـ `+962` |
| Contact email | نفس بريد صفحة الدعم |
| Attachment | فيديو التجربة على جوالين، أو رابطه بالملاحظات |

### Notes (انسخها كما هي، أقل من 4000 بايت)

```
Nazaha is an exam-integrity app for universities. Students sit a paper exam in a hall; the app monitors the student's phone from the QR check-in at the door until the exam ends, and the proctor sees a live list on a second phone. Business model: universities pay per student under a contract outside the app. No in-app purchases, no ads. iPhone only, iOS 16 or later. The app is intended for unlisted distribution; the request form has been sent.

REVIEW ACCESS (no credentials needed)
Real accounts come from the university's directory, so we cannot issue one. The login screen has two review buttons under "تجربة سريعة" (Quick demo). Each tap creates a fresh, full-function account on our live server, in a separate demo university:
- "كدكتور" = proctor
- "كطالب" = student
The steps below use the Arabic labels, with their meaning in brackets.

ONE DEVICE
1. Tap "كدكتور".
2. Tap "جلسة جديدة" (New session), keep the 40 simulated students, tap "فتح الجلسة" (Open).
3. Tap "بدء الامتحان" (Start exam). The live list shows statuses and alerts from the simulated students. Tap a student to decide on an alert.
4. The radar icon in the top bar opens the device finder, which lists nearby Bluetooth devices.
5. Tap "إنهاء الامتحان" (End exam) to see the decisions screen.

TWO DEVICES (full flow, also in the attached video)
1. Device A: "كدكتور", new session without simulated students.
2. Device B: "كطالب". A QR code appears.
3. On A tap "مسح طالب" (Scan student) and scan B. Start the exam on A.
4. On B leave the app or lock and unlock the phone: A shows the alert within seconds.
5. End the exam on A. B returns to normal.

WHAT THE IPHONE APP DOES AND DOES NOT DO
It monitors and reports. It does not lock the device or block apps. It reports: leaving the app, unlocking, screen state, battery level, the phone being lifted (accelerometer), and that a call was answered (CXCallObserver, never the number). It cannot see which app was opened and reads no content. Students see a screen listing what is and is not seen before any permission prompt, and the exam screen shows a "مراقَب" (monitored) badge the whole time.

BACKGROUND MODES
bluetooth-peripheral and bluetooth-central only. During an exam the student's phone publishes one Bluetooth LE service with one readable value (number inside the session, battery, in-app and unlocked flags). The proctor's phone connects to the students of its own session and reads it every four seconds. That is how the proctor knows each phone is present without internet, and each read lets the student's app report an exit while its screen is off. It starts at the scan and stops when the exam ends. Outside an exam the app does nothing in the background.

SIGN-IN (4.8)
Education app that requires an existing education account: the university's Microsoft account, or an account the university issued. No sign-up exists in the app.

ACCOUNT DELETION (5.1.1(v))
Menu > "حذف الحساب" (Delete account), in both demo roles. It removes the password, device link, sign-in sessions and medical note at once. The name, university number, university email and past exam records stay with the university, which keeps them as its official exam record; the user is told this before confirming. The same steps and a request by email are at https://nazaha.unimate.my/en/delete-account.html

OTHER
- The medical note (Health in App Privacy) is typed by the university in its web panel; the app only shows it to that exam's proctor.
- The binary links FamilyControls, DeviceActivity, ManagedSettings and AutomaticAssessmentConfiguration. They are inactive: the build has no such entitlements. We will request them separately.
- The demo buttons are switched on from our server for review and for demonstrations to universities.
- Code push (Shorebird) is used only for bug fixes in Dart code, never to add or change features.
```

الملاحظات مكتوبة للنسخة اللي بدون صوت بالخلفية (البلوتوث بس). النسخة 35 القديمة ما بتنبعت للمراجعة.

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

بيضل خطر حتى لما كل إشي يجهز: حذف الحساب (السيرفر بيخلّي الهوية وبيرجّع الحساب عند الدخول)، وحساب مطوّر فردي لتطبيق فيه بيانات حساسة (5.1.1(ix)). التفاصيل والأسئلة اللي بدها قرارك بالتدقيق.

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
