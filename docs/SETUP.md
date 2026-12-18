# نزاهة — دليل التشغيل والبناء

## 1) قاعدة البيانات (جاهزة)

قاعدة البيانات مطبّقة على مشروع Supabase **unimate** داخل مخطط منفصل اسمه `nazaha`، ولا تلمس أي جدول من جداول unimate.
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

## 5) دخول Microsoft (اختياري)

1. قسم IT في الجامعة يسجّل تطبيقاً في **Microsoft Entra ID** من نوع Mobile، مع Redirect URI: `jo.nazaha://auth`.
2. في Supabase > Edge Functions > Secrets أضف `NZ_MS_CLIENT_ID`. مستأجر كل جامعة بينحفظ بجدول institutions (ms_tenant_id).
3. ابنِ التطبيق مع `--dart-define=NZ_MS_CLIENT_ID=...`.
4. يجب أن يكون بريد الطالب الجامعي موجوداً في قائمة الطلاب المستوردة.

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
