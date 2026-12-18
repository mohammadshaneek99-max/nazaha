/// إعدادات التطبيق. كل قيمة يمكن تغييرها وقت البناء:
/// flutter build apk --dart-define=NZ_INSTITUTION=yu --dart-define=NZ_MS_CLIENT_ID=...
class AppConfig {
  static const supabaseUrl = String.fromEnvironment(
    'NZ_SUPABASE_URL',
    defaultValue: 'https://bzzpanwrwcxgjtainpwn.supabase.co',
  );

  /// المفتاح العام (publishable) — آمن للتضمين في التطبيق.
  static const supabaseKey = String.fromEnvironment(
    'NZ_SUPABASE_KEY',
    defaultValue: 'sb_publishable_K8YPHAg4TvQguB7V8s_tSg_DEQ5eZX0',
  );

  /// رمز الجامعة الافتراضي (يُغيَّر لكل جامعة عند البيع).
  static const institution = String.fromEnvironment('NZ_INSTITUTION', defaultValue: 'demo');

  /// Microsoft Entra ID — يُترك فارغاً لإخفاء زر Microsoft.
  static const msClientId = String.fromEnvironment('NZ_MS_CLIENT_ID', defaultValue: '81d9b490-f8c9-46cc-819c-c28fe58a166a');
  /// مستأجر طلاب الجامعة الهاشمية (HuUniveristy.onmicrosoft.com). لازم مستأجر محدد (مش organizations)
  /// عشان التحقق من المُصدر على الآيفون.
  static const msTenant = String.fromEnvironment('NZ_MS_TENANT', defaultValue: '5cb6ce2a-2f85-4834-8578-a9a8caac5d6f');
  static const msRedirect = String.fromEnvironment(
    'NZ_MS_REDIRECT',
    defaultValue: 'jo.nazaha://auth',
  );

  static bool get microsoftEnabled => msClientId.isNotEmpty;

  /// رابط سياسة الخصوصية المنشورة (مطلوب في متجري Apple وGoogle).
  static const privacyUrl = String.fromEnvironment('NZ_PRIVACY_URL', defaultValue: 'https://mohammadshaneek99-max.github.io/nazaha/privacy.html');

  static const appVersion = '1.0.0';

  // معرّف الشركة في إعلانات البلوتوث (0xFFFF مخصص للتجارب؛ استبدله بمعرّف مسجّل عند النشر التجاري)
  static const bleCompanyId = 0xFFFF;
}
