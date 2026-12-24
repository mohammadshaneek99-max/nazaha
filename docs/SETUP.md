# نزاهة — دليل التشغيل والبناء

## 1) قاعدة البيانات (جاهزة)

قاعدة البيانات مطبّقة على مشروع Supabase **exam-guard** داخل مخطط اسمه `nazaha`، ولا تلمس أي جدول من جداول unimate.
- لا يوجد وصول مباشر للجداول: كل شيء يمر عبر 34 دالة `public.nz_*` تتحقق من رمز الجلسة والدور.
- نظام دخول مستقل عن نظام دخول unimate (حتى لا يظهر طلاب نزاهة كمستخدمين في unimate).
- لإنشاء جامعة جديدة ومديرها (من SQL Editor):

```sql
select nazaha.bootstrap_institution('yu', 'جامعة اليرموك', 'yu.edu.jo', 'admin', 'admin@yu.edu.jo', 'اسم المدير', 'كلمة-مرور-قوية');
```

- لإعادة الاختبار الشامل: شغّل `supabase/tests/e2e_flow.sql` (يستخدم حسابات `demo` وينظف بعده).
- لنقل النظام لمشروع Supabase مستقل لاحقاً: شغّل ملفات `supabase/migrations` بالترتيب، وانشر الدالة، وغيّر `NZ_SUPABASE_URL` و `NZ_SUPABASE_KEY`.

## 2) تطبيق Flutter

المتطلبات: Flutter 3.29 أو أحدث، Android Studio، و Xcode على ماك للآيفون.

```bash
cd app
flutter create --org jo --project-name nazaha --platforms android,ios .
python tool/setup_native.py
flutter pub get
flutter run
```

`flutter create` يولّد الملفات الناقصة فقط ولا يستبدل ملفات نزاهة الموجودة.
`setup_native.py` يعدّل ما يولّده Flutter (minSdk 26، iOS 16، الأذونات، الاستحقاقات). آمن لإعادة التشغيل.

> إن ظهر تعارض في إصدارات الحزم مع إصدار Flutter عندك: `flutter pub upgrade --major-versions`

### إعدادات وقت البناء

```bash
flutter build apk --release \
  --dart-define=NZ_INSTITUTION=demo \
  --dart-define=NZ_MS_CLIENT_ID=<معرّف تطبيق Microsoft> \
  --dart-define=NZ_MS_TENANT=<معرّف مستأجر الجامعة>
```

بدون `NZ_MS_CLIENT_ID` يظهر الدخول بالرقم الجامعي فقط.

## 3) أندرويد

ما يحدث عند بدء الامتحان:
- **إمكانية الوصول** (`GuardAccessibilityService`): أي تطبيق آخر يُفتح يعود فوراً لنزاهة، ويُسجّل كمحاولة خروج. لا يقرأ محتوى الشاشة.
- **عدم الإزعاج الإجباري**: لا مكالمات ولا إشعارات.
- **VPN محلي** (`BlackholeVpnService`): يقطع الإنترنت عن كل التطبيقات ما عدا نزاهة. لا يمر بأي خادم.
- **خدمة مقدّمة** (`LockService`): نبض كل 10 ثوانٍ وإعلان بلوتوث حتى والشاشة مطفأة.
- **بعد إعادة التشغيل** (`BootReceiver`): يعود الحجز تلقائياً إن لم ينتهِ الوقت.
- **مسؤول الجهاز**: يمنع حذف التطبيق.
- **منع تصوير الشاشة** و**تثبيت الشاشة** كطبقات إضافية.

ملاحظات Google Play:
- إذن إمكانية الوصول يتطلب نموذج إفصاح في Play Console وفيديو يشرح الاستخدام. التطبيقات التعليمية للامتحانات مقبولة عادة، لكن القرار لـ Google.
- خدمة المقدمة من نوع `specialUse` تحتاج تبريراً في Play Console (مكتوب في `AndroidManifest.xml`).
- بديل أسهل للبداية: التوزيع المباشر لملف APK داخل الجامعة أو عبر Google Play الخاص بالمؤسسة (Managed Google Play).

## 4) آيفون

بعد `setup_native.py`:
1. افتح `ios/Runner.xcworkspace` في Xcode.
2. في **Signing & Capabilities** للـ Runner: أضف **Family Controls** و **App Groups** (`group.jo.nazaha`). ملف الاستحقاقات `Runner/Runner.entitlements` مربوط مسبقاً.
3. **File > New > Target > Device Activity Monitor Extension** باسم `NazahaMonitor`، ثم استبدل ملفه بـ `ios/NazahaMonitor/NazahaMonitor.swift` واربط `NazahaMonitor.entitlements`، وأضف له App Group نفسها.
4. اضبط Deployment Target للامتداد على 16.0.

استحقاقات تحتاج طلباً من Apple (ابدأ فوراً، تأخذ أسابيع):
- **Family Controls (Distribution)**: https://developer.apple.com/contact/request/family-controls-distribution
- **Automatic Assessment Configuration**: يُطلب من Apple لتطبيقات الامتحانات.

بدون الموافقة يعمل كل شيء على أجهزة التطوير، لكن لا يمكن النشر على المتجر.

## 5) دخول Microsoft لأي جامعة

زر واحد «ادخل بحساب الجامعة» لكل الجامعات اللي على Microsoft 365. الخادم بيعرف الجامعة من حساب Microsoft نفسه
(معرّف المستأجر `tid` داخل الرمز الموقّع)، وبيتأكد إن البريد على نطاق نفس الجامعة. جامعة مش مضافة بتاخذ `NZ_UNIVERSITY_NOT_JOINED`.

### أ) مرة واحدة: تسجيل التطبيق يصير متعدد المستأجرين

بوابة Microsoft Entra (`entra.microsoft.com`) بحساب مسؤول في المستأجر اللي فيه تسجيل التطبيق «Nazaha»
(Application ID: `aab2d0aa-31d7-461c-9c29-bc0c19f82602`):

1. **Identity > Applications > App registrations > Nazaha**.
2. **Authentication > Supported account types**: اختر
   **Accounts in any organizational directory (Any Microsoft Entra ID tenant - Multitenant)** ثم **Save**.
   (نفس الشي من **Manifest**: `"signInAudience": "AzureADMultipleOrgs"`.) لا تختر الخيار اللي فيه personal Microsoft accounts.
3. **Authentication > Platform configurations > Add a platform > Mobile and desktop applications**، وأضف:
   - `jo.nazaha://auth`
4. **Add a platform > Single-page application**، وأضف (لازم تكون من نوع SPA، مش Web، لأن اللوحة بتبدّل الكود من المتصفح بـ PKCE):
   - `https://nazaha.unimate.my/admin/`
   - `https://nazaha.unimate.my/admin/index.html`
   - `https://mohammadshaneek99-max.github.io/nazaha/admin/`
   - `https://mohammadshaneek99-max.github.io/nazaha/admin/index.html`

   اللوحة بترجع على نفس العنوان اللي انفتحت منه، فالعنوان مع `index.html` وبدونه لازم يكونوا مسجلين.
5. **Implicit grant and hybrid flows**: خلّي الخيارين مطفيين. **Allow public client flows**: No.
6. **API permissions**: بس `openid`, `profile`, `email` (Microsoft Graph, Delegated). ما في أي صلاحية ثانية.
7. **Certificates & secrets**: فاضي. التطبيق واللوحة عملاء عامّين (PKCE) وما في سر.
8. **Branding & properties**: اسم التطبيق، رابط سياسة الخصوصية (`privacy.html`)، و Publisher domain نطاق حقيقي (مش `onmicrosoft.com`).

التطبيق واللوحة بيفتحوا `https://login.microsoftonline.com/organizations/oauth2/v2.0/authorize`، يعني حسابات الجامعات والشركات بس.

### ب) لكل جامعة جديدة

1. **معرّف المستأجر من النطاق.** افتح بالمتصفح (بدّل النطاق):
   `https://login.microsoftonline.com/yu.edu.jo/v2.0/.well-known/openid-configuration`
   الحقل `issuer` بيكون `https://login.microsoftonline.com/<tenant id>/v2.0`، والجزء اللي بالنص هو معرّف المستأجر.
   إذا رجع خطأ `invalid_tenant` فالنطاق مش على Microsoft 365.
   لوحة المالك بتعمل نفس البحث لحالها: دالة `nz-microsoft-login` بوضع `tenant_lookup` (للمالك بس).
2. **أضف الجامعة من لوحة المالك**: الاسم، الدولة (JO / SA / AE / EG)، نطاق البريد، معرّف المستأجر.
   - النطاق الرئيسي بيغطي نطاقاته الفرعية (`hu.edu.jo` بيغطي `std.hu.edu.jo`).
   - إذا حسابات الجامعة على نطاق ثاني (مثل `name.onmicrosoft.com`) أضفه بخانة «نطاقات Microsoft إضافية».
   - ما بتقدر جامعتين يتشاركوا بمعرّف مستأجر أو نطاق (`NZ_TENANT_TAKEN` / `NZ_DOMAIN_TAKEN`).
3. **موافقة قسم IT بالجامعة (إذا طلبتها Microsoft).** أول دخول من جامعة جديدة ممكن يطلع «Need admin approval» حسب إعدادات
   الجامعة. مسؤول IT عندهم بيفتح هذا الرابط مرة واحدة وبيوافق:
   `https://login.microsoftonline.com/<tenant id>/adminconsent?client_id=aab2d0aa-31d7-461c-9c29-bc0c19f82602`
4. **التسجيل التلقائي للطلاب** بيشتغل لما البريد رقم جامعي (`2620387@...`) أو على نطاق طلاب (`std.` / `student.` / `students.`).
   غير هيك لازم الجامعة تستورد قائمة الطلاب ببريدهم من لوحتها. الموظفين (مراقب، مدير) لازم ينضافوا دايماً من اللوحة (`NZ_STAFF_NOT_ADDED`).

### ج) إعدادات الخادم

- Supabase > Edge Functions > Secrets: `NZ_MS_CLIENT_ID` (معرّف التطبيق)، و `NZ_MS_REQUIRE_NONCE=true` بعد ما تختفي النسخ القديمة من التطبيق.
- الترحيل `044_any_university_microsoft.sql` لازم ينطبق قبل نشر الدالة الجديدة، والتراجع عنه بـ `supabase/rollback/044_any_university_microsoft.sql`.

## 6) لوحة الجامعة

`admin/index.html` صفحة واحدة. ارفعها على أي استضافة (مثلاً Hostinger) أو افتحها مباشرة من المتصفح. الدخول بحساب مدير فقط.
استيراد الطلاب: ملف CSV بالأعمدة `number, name, faculty, email, verify_code`.

## 7) ما تم اختباره وما يحتاج تجربة على أجهزة حقيقية

تم اختباره فعلياً:
- كل دوال قاعدة البيانات عبر اختبار شامل من 28 خطوة (دخول، تفعيل، QR متغير، QR مزوّر ومنتهي، رمز يدوي، فحص، قرارات، طلب إطفاء، نبض بلوتوث، منع تبديل الجهاز أثناء الامتحان، صلاحيات المدير).
- تطابق حساب QR والرمز اليدوي بين التطبيق والخادم.
- لوحة الجامعة (عرض وتنقل).
- سكربت الإعداد على قوالب Flutter الحالية.

يحتاج تجربة على أجهزة حقيقية (لا يمكن اختباره بدونها):
- بناء التطبيق (لم يكن Flutter SDK متاحاً في بيئة البناء).
- القفل الأصلي على أندرويد وآيفون، وسلوك كل شركة مصنّعة (سامسونج، شاومي...).
- عتبات فحص الأجهزة: `magThreshold = 35` و `bleCloseRssi = -50` في `sweep_screen.dart` تحتاج معايرة في قاعة حقيقية.
- هل درع Screen Time يستثني تطبيق نزاهة نفسه بعد إعادة التشغيل على آيفون.

## 8) حدود صريحة

- لا يمكن منع إطفاء الهاتف بزر الجنب على أي نظام. الإطفاء يُرصد ويُسجّل، والقرار للمراقب.
- على أندرويد يمكن الإقلاع بالوضع الآمن (Safe Mode) فيتوقف التطبيق: يظهر للمراقب «انقطع الاتصال» بالأحمر.
- مكالمات الطوارئ تبقى متاحة دائماً (قانونياً).
- النظام يكشف ويوثّق؛ لا يعد بمنع الغش بنسبة 100٪.
