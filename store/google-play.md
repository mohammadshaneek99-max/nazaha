# Google Play Console — نزاهة

## قبل كل إشي
- **نوع الحساب:** إذا شخصي وانعمل بعد نوفمبر 2023، جوجل بتطلب **تجربة مغلقة: 12 شخص لمدة 14 يوم** قبل النشر للعامة. حساب الشركة (همة ديجيتال) ما عليه هالشرط.
- **الملف:** AAB موقّع بمفتاح رفع ثابت (Upload key). لازم ننشئ المفتاح مرة وحدة ويضل محفوظ كسرّ بـ GitHub. **محمد بيحطه بإيده** (ما بكتب أسرار).

## معلومات المتجر
- **الاسم:** نزاهة - امتحانات بلا غش
- **وصف قصير (80 حرف):** قفل جوال الطالب وقت الامتحان، والمراقب بيشوف كل محاولة خروج فوراً.
- **الوصف الكامل:** نفس الوصف العربي بـ `app-store.md`.
- **التصنيف:** Education
- **البريد:** mohammadshaneek0@gmail.com
- **سياسة الخصوصية:** https://mohammadshaneek99-max.github.io/nazaha/privacy.html

## الوصول للتطبيق (App access → instructions)
No login is required for review: on the login screen tap «تجربة سريعة» then «كدكتور» (proctor) or «كطالب» (student). Full flow needs two devices: proctor taps «مسح طالب» and scans the student's QR code.

## الأذونات الحساسة — شو بنكتب لجوجل

### 1) Accessibility API (الأهم)
- **isAccessibilityTool = false** (مكتوب بالتطبيق).
- **Core functionality:** During an exam started by the proctor, the service detects when the student leaves Nazaha for another app, returns them to the exam screen and reports the exit attempt to the proctor. It only listens to window-state changes, cannot retrieve window content (`canRetrieveWindowContent=false`), and is inactive outside the exam.
- **Prominent disclosure:** شاشة الأذونات بتعرض شرح واضح وزر «موافق، كمّل» قبل ما تفتح الإعدادات.
- **فيديو مطلوب:** تسجيل شاشة قصير (30–60 ثانية): شاشة الأذونات ← رسالة الإفصاح ← تفعيل الخدمة ← امتحان تجريبي ← محاولة الخروج ← الرجوع للتطبيق ← التنبيه عند المراقب. بنرفعه على يوتيوب (غير مدرج) وبنحط الرابط.

### 2) VpnService ⚠️ أعلى خطر رفض
- سياسة جوجل بتسمح بالـ VPN بس لحالات محددة. الـ VPN عنا **محلي** بيقطع الإنترنت وقت الامتحان، بدون سيرفر ولا مرور بيانات.
- **الوصف:** A local, on-device VPN that blocks network access for other apps only while an exam is running. No traffic leaves the device or is routed to any server; it stops automatically when the exam ends.
- **إذا رفضوا:** بنعمل نسخة Play بدون الـ VPN (القفل بيضل شغال بإمكانية الوصول، ورفض المكالمات، وعدم الإزعاج).

### 3) Foreground service (FOREGROUND_SERVICE_SPECIAL_USE)
- **Use case:** Keeps the exam lock active and reports the student's lock status to the proctor during an exam session; shows an ongoing notification and stops when the exam ends.

### 4) Call screening (رفض المكالمات)
- اختياري للطالب. بيرفض المكالمات الجاية وقت الامتحان بس. ما بيقرأ سجل المكالمات ولا الأرقام.

### 5) Device admin
- بيمنع حذف التطبيق وقت الامتحان بس، وبيتعطّل بعده.

### 6) Battery optimization (REQUEST_IGNORE_BATTERY_OPTIMIZATIONS)
- **السبب:** النظام بيوقف المراقبة بالخلفية لما الشاشة تنطفي، فالطالب بيبيّن «انقطع» عند المراقب بالغلط.

## Data safety (أمان البيانات)
| النوع | بنجمعه | بنشاركه | اختياري | الغرض |
|---|---|---|---|---|
| الاسم | نعم | لا | لا | App functionality, Account management |
| معرّفات المستخدم (الرقم الجامعي) | نعم | لا | لا | App functionality |
| معرّف الجهاز | نعم | لا | لا | App functionality, Fraud prevention & security |
| تفاعل التطبيق (أحداث الامتحان) | نعم | لا | لا | App functionality |
| البريد الجامعي | نعم | لا | لا | App functionality, Account management |
| معلومات صحية (العذر الطبي اللي بتسجّله الجامعة) | نعم | لا | نعم | App functionality |
| التشخيص (البطارية، أخطاء الدخول) | نعم | لا | لا | App functionality |
- البيانات مشفّرة أثناء النقل: **نعم**.
- المستخدم بيقدر يطلب حذف بياناته: **نعم** (زر حذف الحساب بالتطبيق + البريد).

## تصنيف المحتوى
- استبيان IARC: تعليم، بدون عنف ولا محتوى للكبار ← **Everyone / 3+**.
- الجمهور المستهدف: **18+** (طلاب جامعة). ما بنختار أطفال.
