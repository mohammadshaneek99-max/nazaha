import 'package:flutter_test/flutter_test.dart';
import 'package:nazaha/config.dart';

void main() {
  test('demo button follows the server flag', () {
    AppConfig.applyRemote({'demo_button': true});
    expect(AppConfig.demoButton, isTrue);
    AppConfig.applyRemote({'demo_button': false});
    expect(AppConfig.demoButton, isFalse);
  });

  test('a build without the full flavor offers no full lock', () {
    expect(AppConfig.fullLock, isFalse);
  });

  test('malformed Microsoft ids are ignored', () {
    final before = AppConfig.msClientId;
    AppConfig.applyRemote({
      'microsoft': {'enabled': true, 'client_id': 'not-a-uuid', 'tenant': 'x'},
    });
    expect(AppConfig.msClientId, before);
  });

  test('sign-in methods are the ones joined universities use', () {
    AppConfig.applyRemote({
      'universities': [
        {'code': 'a', 'name': 'A', 'login': 'microsoft'},
        {'code': 'b', 'name': 'B', 'login': 'password'},
        {'code': 'c', 'name': 'C', 'login': 'password'},
        {'code': 'd', 'name': 'D', 'login': 7},
      ],
    });
    expect(AppConfig.loginMethods, {'microsoft', 'password'});
    AppConfig.applyRemote({'universities': []});
    expect(AppConfig.loginMethods, isEmpty);
  });

  test('Microsoft sign-in stays hidden unless enabled', () {
    AppConfig.applyRemote({'microsoft': {'enabled': false}});
    expect(AppConfig.microsoftEnabled, isFalse);
  });
}
