import 'package:flutter_test/flutter_test.dart';
import 'package:nazaha/config.dart';
import 'package:nazaha/core/login_route.dart';

void main() {
  const tenant = '5cb6ce2a-2f85-4834-8578-a9a8caac5d6f';

  test('a joined university signs in its own way', () {
    final ms = LoginRoute.fromJson({
      'status': 'joined', 'institution': 'hu', 'name': 'الجامعة الهاشمية', 'method': 'microsoft', 'tenant': tenant,
    });
    expect((ms.institution, ms.method, ms.tenant), ('hu', LoginMethod.microsoft, tenant));

    final pw = LoginRoute.fromJson({'status': 'joined', 'institution': 'xx', 'method': 'password', 'tenant': null});
    expect((pw.institution, pw.method), ('xx', LoginMethod.password));
  });

  test('a malformed tenant never reaches the Microsoft page', () {
    final r = LoginRoute.fromJson({'status': 'joined', 'institution': 'xx', 'method': 'microsoft', 'tenant': '../evil'});
    expect(r.method, LoginMethod.password);
    expect(r.tenant, AppConfig.msTenant);
  });

  test('other universities get a clear answer', () {
    Matcher says(String text) => throwsA(isA<UniversityNotJoined>().having((e) => e.message, 'message', contains(text)));
    expect(() => LoginRoute.fromJson({'status': 'not_joined', 'name': 'Cairo University'}), says('Cairo University'));
    expect(() => LoginRoute.fromJson({'status': 'unknown'}), says('بريدك الجامعي'));
  });

  test('address check', () {
    expect(['2620387@std.hu.edu.jo', 'a.b@uaeu.ac.ae'].every(LoginRoute.isEmail), isTrue);
    expect(['2620387', 'a@b', 'a b@hu.edu.jo', '@hu.edu.jo'].any(LoginRoute.isEmail), isFalse);
  });
}
