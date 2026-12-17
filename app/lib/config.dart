/// إعدادات التطبيق. كل قيمة يمكن تغييرها وقت البناء:
/// flutter build apk --dart-define=NZ_INSTITUTION=yu --dart-define=NZ_MS_CLIENT_ID=...
class AppConfig {
  static const supabaseUrl = String.fromEnvironment(
    'NZ_SUPABASE_URL',
    defaultValue: 'https://slkfyblvpewlxrifzrhg.supabase.co',
  );

  /// المفتاح العام (publishable) — آمن للتضمين في التطبيق.
  static const supabaseKey = String.fromEnvironment(
    'NZ_SUPABASE_KEY',
    defaultValue: 'sb_publishable_1otcwSg3NdpjsEmXJWJO7g_yxdXR2xP',
  );

  /// رمز الجامعة الافتراضي (يُغيَّر لكل جامعة عند البيع).
  static const institution = String.fromEnvironment('NZ_INSTITUTION', defaultValue: 'demo');

  /// Microsoft Entra ID — يُترك فارغاً لإخفاء زر Microsoft.
  static const msClientId = String.fromEnvironment('NZ_MS_CLIENT_ID', defaultValue: '');
  static const msTenant = String.fromEnvironment('NZ_MS_TENANT', defaultValue: 'organizations');
  static const msRedirect = String.fromEnvironment(
    'NZ_MS_REDIRECT',
    defaultValue: 'jo.nazaha://auth',
  );

  static bool get microsoftEnabled => msClientId.isNotEmpty;

  /// رابط سياسة الخصوصية المنشورة (مطلوب في متجري Apple وGoogle).
  static const privacyUrl = String.fromEnvironment('NZ_PRIVACY_URL', defaultValue: '');

  static const appVersion = '1.0.0';

  // معرّف الشركة في إعلانات البلوتوث (0xFFFF مخصص للتجارب؛ استبدله بمعرّف مسجّل عند النشر التجاري)
  static const bleCompanyId = 0xFFFF;
}
