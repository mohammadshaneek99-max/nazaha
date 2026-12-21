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
  // النسخة الحقيقية: الجامعة الهاشمية. للعرض التجريبي (بوتات وتجربة سريعة) ابنِ بـ --dart-define=NZ_INSTITUTION=demo
  static const institution = String.fromEnvironment('NZ_INSTITUTION', defaultValue: 'hu');

  /// Microsoft Entra ID. القيم الفعلية بتيجي من السيرفر (nz_app_config) عشان نقدر نشغّل الزر
  /// أو نغيّر التسجيل بدون نسخة جديدة. الزر مخفي لحد ما السيرفر يحكي enabled.
  static String msClientId = const String.fromEnvironment('NZ_MS_CLIENT_ID', defaultValue: 'aab2d0aa-31d7-461c-9c29-bc0c19f82602');

  /// مستأجر طلاب الجامعة الهاشمية. لازم مستأجر محدد (مش organizations) عشان التحقق من المُصدر على الآيفون.
  static String msTenant = const String.fromEnvironment('NZ_MS_TENANT', defaultValue: '5cb6ce2a-2f85-4834-8578-a9a8caac5d6f');
  static const msRedirect = String.fromEnvironment(
    'NZ_MS_REDIRECT',
    defaultValue: 'jo.nazaha://auth',
  );

  static bool microsoftEnabled = false;

  /// زر «تجربة سريعة» بشاشة الدخول. صاحب النظام بيشغّله من لوحته (وقت مراجعة Apple أو عرض)
  /// وبيطفيه بعدها، بدون نسخة جديدة. بنسخة demo ظاهر دايماً.
  static bool demoButton = false;

  static bool get showDemo => institution == 'demo' || demoButton;

  /// بيطبّق الإعدادات اللي رجعت من السيرفر. بيتجاهل أي قيمة شكلها غلط.
  static void applyRemote(Map<String, dynamic> j) {
    demoButton = j['demo_button'] == true;
    final m = j['microsoft'];
    if (m is! Map) return;
    final id = m['client_id'], t = m['tenant'];
    final uuid = RegExp(r'^[0-9a-fA-F-]{36}$');
    if (id is String && uuid.hasMatch(id)) msClientId = id;
    if (t is String && uuid.hasMatch(t)) msTenant = t;
    microsoftEnabled = m['enabled'] == true && msClientId.isNotEmpty;
  }

  /// رابط سياسة الخصوصية المنشورة (مطلوب في متجري Apple وGoogle).
  static const privacyUrl = String.fromEnvironment('NZ_PRIVACY_URL', defaultValue: 'https://mohammadshaneek99-max.github.io/nazaha/privacy.html');

  static const appVersion = '1.0.0';

  // معرّف الشركة في إعلانات البلوتوث (0xFFFF مخصص للتجارب؛ استبدله بمعرّف مسجّل عند النشر التجاري)
  static const bleCompanyId = 0xFFFF;
}
