# Google Play Console: نزاهة

> ما انرفع إشي. هذا الملف هو كل اللي بينكتب بـ Play Console، بالترتيب. المصادر والأسباب: تقرير الفريق `google-play.md`.

## شو اللي بينرفع
- نسخة **play**: مراقبة فقط، زي الآيفون. ما فيها إمكانية الوصول ولا VPN ولا منع الحذف ولا رفض المكالمات ولا عدم الإزعاج.
- نسخة **full** (القفل الكامل) ما بتنرفع على Play أبداً. بتوزّعها الجامعة مباشرة.
- الملف: `nazaha-play.aab` من GitHub ← Actions ← **Android Play bundle** ← Run workflow ← نزّل الـ artifact.

| القدرة | قاعدة Play | القرار |
|---|---|---|
| إمكانية الوصول (إرجاع الطالب للتطبيق) | ممنوع تمنع المستخدم من التعطيل أو الحذف، وبدها إفصاح وفيديو | خارج نسخة Play |
| VPN محلي | بس لتطبيقات الـ VPN أو استثناءات محددة، وبحساب مؤسسة فقط | خارج نسخة Play |
| منع الحذف (Device admin) | ملغي من أندرويد، وبيعتبر إساءة للجهاز | خارج نسخة Play |
| رفض المكالمات، عدم الإزعاج، العرض فوق التطبيقات، استثناء البطارية | ما إلها مبرر كافي لتطبيق امتحانات | خارج نسخة Play |
| خدمة الخلفية (specialUse) | بدها إقرار وفيديو | موجودة، النص تحت |
| البلوتوث، الكاميرا، الإشعارات، التشغيل بعد إعادة التشغيل | أذونات عادية | موجودة |
| تثبيت الشاشة (النظام بيسأل الطالب) | واجهة عامة بموافقة المستخدم | موجودة |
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
- حساب **مؤسسة**: بده رقم D-U-N-S وبيانات مطابقة إله. صفحة جوجل بتحصر شرط التجربة (12 شخص × 14 يوم) بالحسابات الشخصية المنشأة بعد 13-11-2023.
- النقل لحسابك لاحقاً: الحسابين لازم يكونوا فعّالين، بتبعت طلب نقل برقم عملية التسجيل للحسابين، والرد خلال يومي عمل. المستخدمين والتقييمات بينتقلوا، مجموعات التجربة لا.

## 3. إنشاء التطبيق
Create app ← الاسم: `نزاهة` ← اللغة الافتراضية: العربية ← App ← Free.

## 4. App content (بالترتيب)

**Privacy policy:** https://mohammadshaneek99-max.github.io/nazaha/privacy.html

**App access:** "All or some functionality is restricted" ← Add instructions (قبل الإرسال شغّل زر التجربة من لوحة المالك وخلّيه شغّال لآخر المراجعة):
```
No account is needed. On the sign-in screen, under «تجربة سريعة» (Quick demo):
1. Tap «كدكتور» (as proctor): opens a proctor demo with sample students. Start a session and open the live view.
2. Tap «كطالب» (as student): shows the student's QR code and then the exam screen.
The full flow needs two phones: on the proctor phone tap «مسح طالب» (scan student) and scan the QR shown on the student phone.
Real accounts are issued by the university and sign in with the university's Microsoft account.
```

**Ads:** No.

**Content rating:** الفئة Utility/Productivity/Education. كل الأسئلة (عنف، جنس، لغة، مخدرات، مقامرة، تفاعل بين المستخدمين، مشاركة الموقع، مشتريات) **No**. النتيجة المتوقعة Everyone / 3+.

**Target audience:** 18 and over فقط.

**News app:** No. **Government app:** No. **Financial features:** None. **Advertising ID:** No.

**Health apps:** "My app doesn't provide any health features".

**Data safety:**
- Collects or shares user data: **Yes**. Encrypted in transit: **Yes**. Users can request deletion: **Yes** (بعد ما تنحل الملاحظة 2 تحت).

| النوع | بينجمع | بينشارك | إلزامي | الغرض |
|---|---|---|---|---|
| Personal info: Name | نعم | لا | نعم | App functionality, Account management |
| Personal info: Email address (البريد الجامعي) | نعم | لا | نعم | App functionality, Account management |
| Personal info: User IDs (الرقم الجامعي) | نعم | لا | نعم | App functionality, Account management |
| App activity: App interactions (أحداث الامتحان: خروج، فتح الشاشة، رفع الجوال، مكالمة، كاميرا) | نعم | لا | نعم | App functionality, Fraud prevention and security |
| App info and performance: Diagnostics (البطارية، رمز خطأ الدخول) | نعم | لا | نعم | App functionality |
| Device or other IDs (معرّف داخلي للجهاز، الطراز) | نعم | لا | نعم | App functionality, Fraud prevention and security |
| Location, Contacts, Photos, Audio, Messages, Files, Web browsing, Installed apps, Financial, Health | لا | | | |

Supabase مزوّد خدمة، فما بينحسب مشاركة. العذر الطبي بتكتبه الجامعة باللوحة والتطبيق بيعرضه بس، فما بينجمع من الجوال.

**Foreground service (Special use):**
- Description: `From the moment the proctor scans the student's QR code at the hall door until the exam ends, the service reports to the proctor whether the exam app is in front, whether the screen is on, the battery level and that the phone is still in the hall (Bluetooth beacon). An ongoing notification "وضع الامتحان مفعّل" is shown the whole time.`
- User impact if deferred: `The proctor would see the student as disconnected and would have to stop the exam for that student.`
- It starts when: the student shows the QR and the proctor scans it. It stops: when the exam ends or the proctor finishes the student.
- فيديو (غير مدرج على يوتيوب، دقيقة): افتح التطبيق ← «كطالب» ← المسح من جوال المراقب ← الإشعار الدائم ← نهاية الامتحان واختفاء الإشعار.

**ما في إقرارات ثانية:** نسخة Play ما فيها Accessibility ولا VPN ولا أذونات حساسة. الفحص الآلي بيفشّل البناء إذا رجع واحد منها.

## 5. Store listing

**App name (30):** `نزاهة: نزاهة الامتحانات` / EN: `Nazaha: Exam Integrity`

**Short description (80):**
- AR: `المراقب بيعرف فوراً إذا الطالب طلع من التطبيق أو فتح جواله وقت الامتحان.`
- EN: `Tells the proctor at once if a student leaves the app or opens the phone.`

**Full description (AR):**
```
نزاهة بيساعد الجامعات تحمي الامتحانات الورقية من الغش بالجوال.

على باب القاعة المراقب بيمسح رمز الطالب. من هاي اللحظة لنهاية الامتحان، نزاهة بيبلّغ المراقب إذا الطالب طلع من التطبيق أو فتح جواله. التطبيق ما بيقفل الجوال وما بيمنع أي إشي: بيراقب وبيبلّغ بس.

للمراقب:
• قائمة حيّة بحالة كل طالب وتنبيه عند أي خروج.
• كاشف أجهزة البلوتوث القريبة بالقاعة.
• إنهاء الامتحان لكل الطلاب مرة وحدة.

للطالب:
• اعرض رمزك للمراقب، وخلّي نزاهة مفتوح والشاشة مطفية.
• إشعار ظاهر طول ما المراقبة شغّالة، وشاشة «شو بينشاف وشو لا» قبل أي إذن.

شو بينسجّل وقت الامتحان بس: الخروج من التطبيق، فتح الشاشة، نسبة البطارية، رفع الجوال، وإنه في مكالمة أو الكاميرا اشتغلت. بدون أي صورة أو صوت أو رقم أو محتوى من جوالك، وبدون موقعك.

الحسابات بتصدرها الجامعة. الطالب اللي ما بده يستخدم التطبيق بيسلّم جواله للمراقب.
```

**Full description (EN):**
```
Nazaha helps universities protect paper exams from phone-based cheating.

At the hall door the proctor scans the student's code. From then until the exam ends, Nazaha tells the proctor if the student leaves the app or opens the phone. It does not lock the phone or block anything: it monitors and reports.

For proctors: a live list of every student with alerts, a scanner for nearby Bluetooth devices, and one tap to end the exam.

For students: show your code, keep Nazaha open and the screen off. A notification is visible while monitoring runs, and a "what is seen" screen comes before any permission.

Recorded during the exam only: leaving the app, opening the screen, battery level, lifting the phone, and that a call or the camera was active. No picture, sound, number, content or location. Accounts are issued by the university. A student who prefers not to use the app hands the phone to the proctor.
```

- **Category:** Education. **Email:** نفس بريد صفحة الخصوصية (تأكد إنه شغّال). **Countries:** الأردن فقط بالبداية.
- **Graphics:** أيقونة 512×512، صورة 1024×500، وصورتين للشاشة على الأقل. ولا وحدة موجودة بالمستودع لسا.

## 6. الرفع
1. Testing ← Internal testing ← Create release ← ارفع `nazaha-play.aab` ← أضف حالك كمختبر وجرّب على جوال حقيقي.
2. حساب شخصي: Closed testing مع 12 مختبر 14 يوم، بعدها Apply for production. حساب مؤسسة: Production مباشرة.
3. Production ← Create release ← الأردن ← Send for review.

## لازم تنحل قبل الإرسال
1. صفحة الخصوصية بتذكر إمكانية الوصول والـ VPN كميزات أندرويد. لازم تقول إنها بس بالنسخة اللي بتوزّعها الجامعة.
2. جوجل بتطلب رابط ويب لطلب حذف الحساب، وإنه البيانات المرتبطة تنحذف أو ينذكر شو بيضل. ما في صفحة، والحذف الحالي بيخلّي الاسم والرقم والبريد.
3. سياسة جوجل لتطبيقات المراقبة بتسمح بس بمراقبة الأهل والمؤسسات. نزاهة بيبعت حالة جوال الطالب للمراقب، فممكن المراجع يسأل. الجواب الصادق: الطالب نفسه بيشغّله، بإشعار ظاهر، لوقت الامتحان بس، وبقرار الجامعة.
4. الصور والفيديو.
