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

  test('Microsoft sign-in stays hidden unless enabled', () {
    AppConfig.applyRemote({'microsoft': {'enabled': false}});
    expect(AppConfig.microsoftEnabled, isFalse);
  });
}
