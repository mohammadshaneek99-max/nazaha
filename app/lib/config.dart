import 'package:flutter/services.dart' show appFlavor;

/// Build-time configuration. Every value can be overridden with --dart-define:
/// flutter build ipa --dart-define=NZ_INSTITUTION=yu
class AppConfig {
  static const supabaseUrl = String.fromEnvironment(
    'NZ_SUPABASE_URL',
    defaultValue: 'https://bzzpanwrwcxgjtainpwn.supabase.co',
  );

  /// Publishable key: safe to ship; all access goes through SECURITY DEFINER functions.
  static const supabaseKey = String.fromEnvironment(
    'NZ_SUPABASE_KEY',
    defaultValue: 'sb_publishable_K8YPHAg4TvQguB7V8s_tSg_DEQ5eZX0',
  );

  /// Only the Android `full` flavor has the optional full lock; the `play` flavor and iOS monitor.
  static const fullLock = appFlavor == 'full';

  /// Institution code this build signs in to. `demo` builds expose the one-tap trial.
  static const institution = String.fromEnvironment('NZ_INSTITUTION', defaultValue: 'hu');

  /// Entra ID values are overridden by nz_app_config so the sign-in button can be
  /// switched or re-pointed without shipping a build. Hidden until the server enables it.
  static String msClientId = const String.fromEnvironment('NZ_MS_CLIENT_ID', defaultValue: 'aab2d0aa-31d7-461c-9c29-bc0c19f82602');

  /// A concrete tenant (not `organizations`) is required to validate the token issuer on iOS.
  static String msTenant = const String.fromEnvironment('NZ_MS_TENANT', defaultValue: '5cb6ce2a-2f85-4834-8578-a9a8caac5d6f');
  static const msRedirect = String.fromEnvironment(
    'NZ_MS_REDIRECT',
    defaultValue: 'jo.nazaha://auth',
  );

  static bool microsoftEnabled = false;

  /// Toggled by the platform owner (App Review, live demos) without a new build.
  static bool demoButton = false;

  static bool get showDemo => institution == 'demo' || demoButton;

  /// Joined universities, for students who sign in by number and have no university address.
  static List<({String code, String name, bool microsoft})> universities = const [];

  /// Sign-in methods at least one joined university uses; the login screen offers no others.
  static Set<String> loginMethods = const {};

  /// Applies server config; malformed values are ignored rather than trusted.
  static void applyRemote(Map<String, dynamic> j) {
    demoButton = j['demo_button'] == true;
    final u = j['universities'];
    if (u is List) {
      universities = [
        for (final x in u)
          if (x is Map && x['code'] is String && x['name'] is String) 
            (code: x['code'] as String, name: x['name'] as String, microsoft: x['login'] == 'microsoft'),
      ];
      loginMethods = {
        for (final x in u)
          if (x is Map && x['login'] is String) x['login'] as String,
      };
    }
    final m = j['microsoft'];
    if (m is! Map) return;
    final id = m['client_id'], t = m['tenant'];
    final uuid = RegExp(r'^[0-9a-fA-F-]{36}$');
    if (id is String && uuid.hasMatch(id)) msClientId = id;
    if (t is String && uuid.hasMatch(t)) msTenant = t;
    microsoftEnabled = m['enabled'] == true && msClientId.isNotEmpty;
  }

  /// Public privacy policy, required by both app stores.
  static const privacyUrl = String.fromEnvironment('NZ_PRIVACY_URL', defaultValue: 'https://mohammadshaneek99-max.github.io/nazaha/privacy.html');

  static const appVersion = '1.0.0';
}
