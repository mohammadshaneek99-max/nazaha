import '../config.dart';
import 'api.dart';

enum LoginMethod { microsoft, password }

/// How the typed address signs in. The server decides, so a new university needs no app update.
class LoginRoute {
  final String institution;
  final String? name;
  final LoginMethod method;
  final String tenant;

  /// The server's own name for the method, which may be one this build only knows as a secondary step.
  final String methodId;

  const LoginRoute({
    required this.institution,
    this.name,
    required this.method,
    required this.tenant,
    this.methodId = '',
  });

  /// Straight to Microsoft without typing an address first.
  factory LoginRoute.microsoft() =>
      LoginRoute(institution: AppConfig.institution, method: LoginMethod.microsoft, tenant: AppConfig.msTenant);

  /// Number-and-password sign-in; without a [name] it is the university this build was made for.
  factory LoginRoute.byNumber({String institution = AppConfig.institution, String? name}) =>
      LoginRoute(institution: institution, name: name, method: LoginMethod.password, tenant: AppConfig.msTenant);

  factory LoginRoute.fromJson(Map<String, dynamic> j) {
    if (j['status'] != 'joined') {
      throw UniversityNotJoined(j['status'] == 'not_joined' ? j['name'] as String? : null);
    }
    final tenant = j['tenant'];
    final valid = tenant is String && RegExp(r'^[0-9a-fA-F-]{36}$').hasMatch(tenant);
    return LoginRoute(
      institution: j['institution'] as String,
      name: j['name'] as String?,
      method: j['method'] == 'microsoft' && valid ? LoginMethod.microsoft : LoginMethod.password,
      tenant: valid ? tenant : AppConfig.msTenant,
      methodId: j['method'] is String ? j['method'] as String : '',
    );
  }

  static final _email = RegExp(r'^[^@\s]{1,64}@[a-zA-Z0-9-]+(\.[a-zA-Z0-9-]+)+$');
  static bool isEmail(String value) => _email.hasMatch(value);

  static Future<LoginRoute> of(String email) async {
    final r = await Api.instance.rpc('nz_login_route', {'p_email': email});
    return LoginRoute.fromJson(Map<String, dynamic>.from(r as Map));
  }
}

/// The address belongs to no university that uses Nazaha. [name] is set when the university is known.
class UniversityNotJoined implements Exception {
  final String? name;
  UniversityNotJoined(this.name);

  String get message => name == null
      ? 'ما عرفنا هالجامعة. تأكد إنك كاتب بريدك الجامعي مش الشخصي'
      : 'جامعتك ($name) لسا مش مشتركة بنزاهة';
}
