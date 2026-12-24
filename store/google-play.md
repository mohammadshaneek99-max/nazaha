# Google Play Console: نزاهة

> ما انرفع إشي. هذا الملف هو كل اللي بينكتب بـ Play Console، بالترتيب. ترتيب الخطوات وشو لسا واقف: `store/SUBMIT.md`. التدقيق ومصادره: `store/approval-audit.md`. التعامل مع المراجعة والرفض: `store/review-playbook.md`.

آخر مراجعة: 25-12-2026، على فرع `integration`.

> **انضافت:** علامة `isMonitoringTool` صارت موجودة. كان النص: بملف الأندرويد (شغل مهندس، سطر واحد). جوجل بتطلبها من كل تطبيق مراقبة، وبدونها الرفض شبه أكيد. وحتى معها: سياسة جوجل بتسمح بالمراقبة للأهل ولأصحاب العمل بس، والطالب مش واحد منهم، فممكن جوجل ترفض النوع كله. التفاصيل بالتدقيق (P1 و P2).

## شو اللي بينرفع
- نسخة **play**: مراقبة فقط، زي الآيفون. ما فيها إمكانية الوصول ولا VPN ولا منع الحذف ولا رفض المكالمات ولا عدم الإزعاج.
- نسخة **full** (القفل الكامل) ما بتنرفع على Play أبداً. بتوزّعها الجامعة مباشرة.
- **ممنوع** أي رابط أو ذكر لنسخة full بصفحة المتجر أو بالموقع أو بأي رسالة بتوصل لمستخدم Play: جوجل بتعتبر الرابط لنسخة مخالفة خارج المتجر مخالفة بحد ذاتها. اليوم ما في ولا رابط.
- الملف: `nazaha-play.aab` من GitHub ← Actions ← **Android Play bundle** ← Run workflow ← نزّل الـ artifact.

| القدرة | قاعدة Play | القرار |
|---|---|---|
| إمكانية الوصول (إرجاع الطالب للتطبيق) | ممنوع تمنع المستخدم من التعطيل أو الحذف، وبدها إفصاح وفيديو | خارج نسخة Play |
| VPN محلي | بس لتطبيقات الـ VPN أو استثناءات محددة، وبحساب مؤسسة فقط | خارج نسخة Play |
| منع الحذف (Device admin) | ملغي من أندرويد، وبيعتبر إساءة للجهاز | خارج نسخة Play |
| رفض المكالمات، عدم الإزعاج، العرض فوق التطبيقات، استثناء البطارية | ما إلها مبرر كافي لتطبيق امتحانات | خارج نسخة Play |
| خدمة الخلفية (specialUse) | بدها إقرار وفيديو | موجودة، النص تحت |
| البلوتوث، الكاميرا، الإشعارات، التشغيل بعد إعادة التشغيل | أذونات عادية | موجودة |
| تثبيت الشاشة (النظام بيسأل الطالب، وبيقدر يلغيه بأي وقت) | واجهة عامة بموافقة المستخدم؛ صفحة «إساءة استخدام الجهاز» ما بتذكره | موجودة، ومذكورة بالوصف |
| علامة `isMonitoringTool` | مطلوبة من كل تطبيق مراقبة، بكل نسخة وكل مسار | **ناقصة**: لازم تنضاف بقيمة `other` قبل أي رفع |
| إشعارات من السيرفر للمراقب | بدها Firebase | مش موجودة بالأندرويد: التنبيه بيظهر والتطبيق مفتوح بس، فالوصف ما بيوعد فيها |
| تحديثات Shorebird | الكود التنفيذي لازم يجي من Play | نسخة Play بدونها |

## 1. مفتاح الرفع (مرة وحدة، محمد بإيده)
ما حدا غيرك بيعمل المفتاح ولا بيشوفه.
1. على جهازك (Java منصّب): `keytool -genkeypair -v -keystore upload.jks -keyalg RSA -keysize 2048 -validity 10000 -alias upload`. بيسألك عن كلمة سر، اختارها واحفظها بمدير كلمات السر.
2. احفظ نسخة من `upload.jks` بمكان آمن خارج المستودع.
3. حوّله لنص: `base64 -w0 upload.jks` (ماك: `base64 -i upload.jks`).
4. GitHub ← المستودع ← Settings ← Secrets and variables ← Actions، أضف أربعة:
   - `ANDROID_UPLOAD_KEYSTORE_BASE64`: النص من الخطوة 3
   - `ANDROID_UPLOAD_KEYSTORE_PASSWORD`: كلمة سر الملف
   - `ANDROID_UPLOAD_KEY_ALIAS`: `upload`
   - `ANDROID_UPLOAD_KEY_PASSWORD`: كلمة سر المفتاح
5. **Play App Signing**: بيتفعّل لحاله مع أول رفع. جوجل بتحتفظ بمفتاح التوقيع النهائي، ومفتاحك للرفع بس. إذا ضاع بتطلب "Request upload key reset" وما بتخسر التطبيق.

بدون الأسرار الأربعة الملف بيطلع باسم `nazaha-play-unsigned` وجوجل بترفضه.

## 2. الحساب
- الرفع على حساب **مؤسسة** (حساب أفران تفاحة). صفحة جوجل بتحصر شرط التجربة المغلقة (12 شخص × 14 يوم) بالحسابات الشخصية المنشأة بعد 13-11-2023، فحساب المؤسسة بينشر مباشرة.
- اسم المطوّر اللي بيظهر تحت اسم التطبيق على المتجر هو اسم الحساب. إذا الحساب باسم المخبز، الجامعة والمراجع بيشوفوا تطبيق مراقبة امتحانات ناشره مخبز. القرار بـ`SUBMIT.md`.
- النقل لحساب ثاني لاحقاً ممكن: الحسابين لازم يكونوا فعّالين، بتبعت طلب نقل برقم عملية التسجيل للحسابين. المستخدمين والتقييمات بينتقلوا، مجموعات التجربة لا.

## 3. إنشاء التطبيق
Create app ← الاسم: `نزاهة - مراقبة الامتحانات` ← اللغة الافتراضية: العربية (ar) ← App ← Free. بعدها من Store listing ← Manage translations أضف English (en-US).

## 4. App content (بالترتيب)

**Privacy policy:** `https://nazaha.unimate.my/privacy.html` (الإنجليزية: `https://nazaha.unimate.my/en/privacy.html`)

**App access:** "All or some functionality is restricted" ← Add instructions (قبل الإرسال شغّل زر التجربة من لوحة المالك وخلّيه شغّال لآخر المراجعة):
```
No account is needed. The app follows the phone's language (Arabic labels in brackets). On the sign-in screen, under "Quick demo" («تجربة سريعة»):
1. Tap "As a proctor" («كدكتور»): opens a proctor demo. Tap "New session", keep the simulated students, "Open session", "Start the exam".
2. Tap "As a student" («كطالب»): shows the student's QR code and then the exam screen.
The full flow needs two phones: on the proctor phone tap "Scan a student" and scan the QR shown on the student phone. Android then asks the student to confirm screen pinning; it can be undone at any time.
Typed accounts in the same demo university, if you prefer: the username and password fields above (proctor); student: [STUDENT LOGIN]. Choose "Sign in with university number".
The demo buttons are switched on from our server for review and for demonstrations to universities.
Real users sign in with the Microsoft or Google Workspace account their university gave them, or with a code sent to their university email.
```
بدّل `[STUDENT LOGIN]` بحساب الطالب التجريبي قبل اللصق (القرار 1 بـ`SUBMIT.md`). إذا قررت بدون حسابات مكتوبة احذف سطر Typed accounts.

**Ads:** No.

**Content rating:** الفئة Utility/Productivity/Education. كل الأسئلة (عنف، جنس، لغة، مخدرات، مقامرة، تفاعل بين المستخدمين، مشاركة الموقع، مشتريات) **No**. النتيجة المتوقعة Everyone / 3+.

**Target audience:** `16-17` و`18 and over` (بعض طلاب السنة الأولى عمرهم 17). لا تختار أي فئة تحت 13: هاي بتدخّل التطبيق بسياسة العائلات.

**News app:** No. **Government app:** No. **Financial features:** None. **Advertising ID:** No.

**Health apps:** "My app doesn't provide any health features".

**Data safety:**
- Collects or shares user data: **Yes**. Encrypted in transit: **Yes**.
- Provides a way to request deletion: **Yes**. Delete account URL: `https://nazaha.unimate.my/delete-account.html`. بالخانة اللي بتسأل شو بيضل: `If the student sat an exam, the university keeps the student's name, university number and exam record, marked as a deleted account, as its official exam record. The email, password, phone link, sign-in sessions and medical note are deleted.`

| النوع بـ Play | شو هو فعلياً | بينجمع | بينشارك | إلزامي | الغرض |
|---|---|---|---|---|---|
| Personal info: Name | الاسم من الجامعة أو من حساب مايكروسوفت أو جوجل الجامعي | نعم | لا | نعم | App functionality, Account management |
| Personal info: Email address | البريد الجامعي | نعم | لا | نعم | App functionality, Account management |
| Personal info: User IDs | الرقم الجامعي ورقم الحساب | نعم | لا | نعم | App functionality, Account management |
| App activity: App interactions | الخروج من التطبيق والرجوع له | نعم | لا | نعم | App functionality, Fraud prevention, security, and compliance |
| App activity: Other actions | حالة الشاشة، فتح القفل، رفع الجوال، إنه في مكالمة، إنه الكاميرا الخلفية اشتغلت، إعادة التشغيل | نعم | لا | نعم | App functionality, Fraud prevention, security, and compliance |
| App activity: Other user-generated content | نص الاعتراض، واسم المادة والقاعة ورقم المقعد اللي بيكتبهم المراقب | نعم | لا | لا | App functionality |
| App info and performance: Diagnostics | نسبة البطارية، ورموز أخطاء الدخول | نعم | لا | نعم | App functionality |
| Device or other IDs | رقم داخلي للجهاز بيصدره السيرفر، مع الطراز ونسخة النظام | نعم | لا | نعم | App functionality, Fraud prevention, security, and compliance |
| Location, Contacts, Photos and videos, Audio, Messages, Files and docs, Calendar, Web browsing, Installed apps, Financial info, Health and fitness | | لا | | | |

- نفس البيانات المعلنة لأبل (`app-store.md` قسم 5) ونفس `docs/legal/data-map`. فرقين مقصودين:
  - نتيجة تفتيش الطالب (عدد أجهزة البلوتوث القريبة جداً وقراءة المغناطيسية) ما إلها نوع بقائمة جوجل؛ أقرب نوع إلها `Other actions`، ومذكورة بالسياسة.
  - العذر الطبي بتكتبه الجامعة من لوحة الويب والتطبيق بيعرضه بس، فما بينجمع من الجوال حسب تعريف جوجل. عند أبل معلن `Health` احتياطاً.
- اسم التطبيق اللي انفتح وقت الامتحان بينسجّل بس بنسخة full، ومش موجود بنسخة Play، فـ`Installed apps` = لا.
- Supabase مزوّد خدمة، فما بينحسب مشاركة.
- Location = لا: التطبيق ما بيقرأ الموقع أبداً. على أندرويد 11 وأقدم النظام بيسمّي إذن البلوتوث «الموقع»، وهذا مكتوب بالوصف.

**Foreground service (Special use):**
- Description: `From the moment the proctor scans the student's QR code at the hall door until the exam ends, the service reports to the proctor whether the exam app is in front, whether the screen is on, the battery level and that the phone is still in the hall (Bluetooth beacon). An ongoing notification "وضع الامتحان مفعّل" is shown the whole time.`
- User impact if deferred: `The proctor would see the student as disconnected and would have to stop the exam for that student.`
- It starts when: the student shows the QR and the proctor scans it. It stops: when the exam ends or the proctor finishes the student.
- فيديو (غير مدرج على يوتيوب، دقيقة): افتح التطبيق ← «كطالب» ← المسح من جوال المراقب ← نافذة تثبيت الشاشة من أندرويد ← الإشعار الدائم ← نهاية الامتحان واختفاء الإشعار. لازم يبين إنه الطالب هو اللي بدأ، مش إشي اشتغل لحاله.
- إذا جوجل قالت إنه النوع المناسب `connectedDevice`: الجواب إنه شغل الخدمة الأساسي تبليغ حالة التطبيق والشاشة، وهذا ما إله نوع، والبلوتوث جزء منه بس.

**ما في إقرارات ثانية:** نسخة Play ما فيها Accessibility ولا VPN ولا أذونات حساسة. الفحص الآلي بيفشّل البناء إذا رجع واحد منها.

## 5. Store listing

| الخانة | عربي (ar) | English (en-US) |
|---|---|---|
| App name (30) | `نزاهة - مراقبة الامتحانات` | `Nazaha - Exam Monitoring` |
| Short description (80) | `لامتحانات الجامعات: يعرف مراقب القاعة فوراً إذا ترك الطالب التطبيق أو فتح هاتفه.` | `For university exams: the proctor is told at once if a student opens the phone.` |

**Full description (ar):**
```
نزاهة يساعد الجامعات على ضبط استخدام الهاتف في الامتحانات الورقية داخل القاعة.

كيف يعمل
عند باب القاعة يعرض الطالب رمزه، ويمسحه المراقب بهاتفه. من تلك اللحظة حتى نهاية الامتحان يبقى نزاهة مفتوحاً على هاتف الطالب والشاشة مطفأة. إذا خرج الطالب من التطبيق أو فتح هاتفه، يظهر ذلك عند المراقب فوراً.

نزاهة يراقب ويبلّغ. عند بدء المراقبة يطلب من أندرويد تثبيت شاشته، ويسألك الهاتف أولاً وتستطيع إلغاء التثبيت في أي وقت، ويظهر ذلك عند المراقب. لا يحذف شيئاً ولا يمنع الهاتف من العمل.

للمراقب
• قائمة حيّة بحالة كل طالب، وتنبيه عند أي خروج.
• كاشف الأجهزة: يعرض أجهزة البلوتوث النشطة القريبة ويساعد على تحديد مكانها.
• تسجيل الطالب الذي لا يحمل هاتفاً.
• بعد كل تنبيه القرار للمراقب: عذر أو مخالفة.

للطالب
• شاشة واحدة: اسم المادة والوقت المتبقي.
• إشعار ظاهر طوال مدة المراقبة، وشاشة توضّح ما يراه المراقب وما لا يراه قبل أي إذن.
• سجل امتحاناته، وحق الاعتراض على أي مخالفة.

الخصوصية
نزاهة لا يقرأ الصور ولا الرسائل ولا أي محتوى على الهاتف، ولا يسجّل صوتاً أو صورة، ولا يحدد الموقع. من المسح حتى نهاية الامتحان فقط يسجّل: الخروج من التطبيق، فتح الهاتف، حالة الشاشة، نسبة البطارية، رفع الهاتف عن الطاولة، وأن مكالمة أُجيبت أو أن الكاميرا الخلفية اشتغلت (بلا رقم ولا صورة).

نزاهة لا يقرأ موقعك أبداً. على أندرويد 11 وما قبله يسمّي النظام إذن البلوتوث «الموقع».

الحسابات
الدخول بحساب الجامعة فقط: حساب مايكروسوفت أو جوجل الذي أعطتك إياه جامعتك، أو رمز يصل بريدك الجامعي. تستطيع حذف حسابك من القائمة داخل التطبيق في أي وقت. الطالب الذي لا يرغب باستخدام التطبيق يسلّم هاتفه للمراقب.

اللغة
العربية والإنجليزية، وتغيّرها من القائمة.
```

**Full description (en-US):**
```
Nazaha helps universities keep phones out of in-person, paper exams.

How it works
At the hall door the student shows a code and the proctor scans it. From that moment until the exam ends, Nazaha stays open on the student's phone with the screen off. If the student leaves the app or opens the phone, the proctor sees it right away.

Nazaha monitors and reports. When monitoring starts it asks Android to pin its screen; the phone asks you first and you can unpin at any time, which the proctor is told. It deletes nothing and does not stop the phone from working.

For proctors
• A live list with each student's status, and an alert on every exit.
• Device finder: lists active Bluetooth devices nearby and helps locate them.
• A way to record a student who has no phone.
• After each alert the proctor decides: excused or violation.

For students
• One screen with the course name and the time left.
• A notification stays visible while monitoring runs, and a screen explains what the proctor can and cannot see before any permission.
• Their exam record, and the right to appeal a violation.

Privacy
Nazaha does not read photos, messages or any content on the phone, does not record audio or video, and does not use location. Only from the scan until the exam ends it records: leaving the app, opening the phone, screen state, battery level, the phone being lifted from the desk, and that a call was answered or the back camera came on (never a number or a picture).

Nazaha never reads your location. On Android 11 and older the system labels the Bluetooth permission as location.

Accounts
Sign-in is with a university account only: the Microsoft or Google account your university gave you, or a code sent to your university email. You can delete your account from the menu at any time. A student who prefers not to use the app hands the phone to the proctor.

Language
Arabic and English. Change it from the menu.
```

- **Category:** Education. **Tags:** بتنختار من قائمة Play Console: `Education` وأي وسم عن الجامعات أو الامتحانات إذا موجود. **Countries:** الأردن فقط بالبداية.
- **كلمات البحث:** جوجل ما عنده خانة كلمات؛ بيقرأ الاسم والوصفين، وتكرار الكلمات مخالفة. وين بتنحط كل كلمة: `store/keywords.md` قسم 4.
- **Contact details:** Email: نفس بريد صفحة الدعم. Website: `https://nazaha.unimate.my/`.
- **Graphics** (جاهزة بـ`store/assets/play/`، مرسومة بالكود من أيقونة التطبيق وشاشاته):

| الخانة | الملف |
|---|---|
| App icon 512 × 512 | `icon-512.png` |
| Feature graphic 1024 × 500 | عربي `feature-ar-1024x500.png`، إنجليزي `feature-en-1024x500.png` |
| Phone screenshots 1080 × 1920 (6 لكل لغة، بالترتيب 1 إلى 6) | `ar/phone/` و`en/phone/` |

  إعادة التوليد: `python3 store/tools/play_graphics.py` و`python3 store/tools/play_screenshots.py <مجلد صور المتجر من فرع screenshots>`. التطبيق صار بالإنجليزي كمان، فصور `en/phone/` لازم تنعاد من فرع `screenshots` بعد أول تشغيل للاختبارات على هذا الفرع، وتتأكد بعينك إنه الشاشة جوّا الصورة إنجليزية.

## 6. الرفع
1. Testing ← Internal testing ← Create release ← ارفع `nazaha-play.aab` ← أضف حالك كمختبر وجرّب على جوال حقيقي.
2. حساب شخصي: Closed testing مع 12 مختبر 14 يوم، بعدها Apply for production. حساب مؤسسة: Production مباشرة.
3. Production ← Create release ← الأردن ← Send for review.

## بيضل مفتوح قبل الإرسال
1. علامة `isMonitoringTool` بقيمة `other` (شغل مهندس). بدونها ما في رفع.
2. سياسة جوجل لتطبيقات المراقبة بتسمّي الأهل وأصحاب العمل بس، وبتقول «ولا أي حدا ثاني حتى بعلمه وموافقته». نزاهة بيبعت حالة جوال الطالب للمراقب، فهو تطبيق مراقبة بتعريفهم. الجواب الصادق إذا سألوا: الجامعة هي اللي بتشغّله، الطالب نفسه بيبدأه بمسح رمزه، إشعار ظاهر طول الوقت، لوقت الامتحان بس، وما بيقرأ أي محتوى. ممكن يقبلوا وممكن يرفضوا النوع كله. القرار 5 بـ`SUBMIT.md`.
3. حذف الحساب: صار حقيقي بالكود (053) والصفحة جاهزة، بس 053 والموقع مش منزّلين لسا.
4. شاشة «شو بينشاف» قبل الأذونات ما بتذكر تثبيت الشاشة، وزرّها «فهمت» مش «أوافق». جوجل بتطلب إفصاح وموافقة صريحة قبل الإذن (شغل مهندس).
5. فيديو خدمة الخلفية (دقيقة، غير مدرج على يوتيوب).
6. اسم الناشر: حساب المؤسسة باسم المخبز. القرار 6 بـ`SUBMIT.md`.
7. الباقي والترتيب: `store/SUBMIT.md`.
