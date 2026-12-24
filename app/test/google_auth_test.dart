import 'package:flutter_test/flutter_test.dart';
import 'package:nazaha/core/google_auth.dart';
import 'package:nazaha/ui/auth/google_step.dart';

const ios = '1234567890-abcdefghij0123456789.apps.googleusercontent.com';
const android = '1234567890-zyxwvutsrq9876543210.apps.googleusercontent.com';

void main() {
  group('config', () {
    test('each platform takes its own client id', () {
      final c = GoogleConfig.fromRemote({
        'google': {'enabled': true, 'ios_client_id': ios, 'android_client_id': android},
      });
      expect(c.clientId(ios: true), ios);
      expect(c.clientId(ios: false), android);
    });

    test('switched off, missing or malformed settings give no client id', () {
      final off = GoogleConfig.fromRemote({
        'google': {'enabled': false, 'ios_client_id': ios},
      });
      expect(off.clientId(ios: true), isEmpty);
      final bad = GoogleConfig.fromRemote({
        'google': {'enabled': true, 'ios_client_id': 'evil.example', 'android_client_id': 7},
      });
      expect(bad.clientId(ios: true), isEmpty);
      expect(bad.clientId(ios: false), isEmpty);
      expect(GoogleConfig.fromRemote({'microsoft': {}}).clientId(ios: true), isEmpty);
      expect(GoogleConfig.fromRemote({'google': 'yes'}).clientId(ios: true), isEmpty);
      expect(GoogleConfig.fromRemote(null).clientId(ios: true), isEmpty);
    });

    test('a platform without a client stays off while the other works', () {
      final c = GoogleConfig.fromRemote({
        'google': {'enabled': true, 'ios_client_id': ios},
      });
      expect(c.clientId(ios: true), ios);
      expect(c.clientId(ios: false), isEmpty);
    });
  });

  group('authorize request', () {
    test('the redirect is the client id reversed', () {
      expect(GoogleAuth.redirectFor(ios), 'com.googleusercontent.apps.1234567890-abcdefghij0123456789:/oauth2redirect');
    });

    test('carries PKCE, state, nonce and the organisation hint', () {
      final u = GoogleAuth.authorizeUri(clientId: ios, state: 'st', nonceClaim: 'nc', challenge: 'ch');
      expect(u.origin, 'https://accounts.google.com');
      expect(u.path, '/o/oauth2/v2/auth');
      final q = u.queryParameters;
      expect(q['client_id'], ios);
      expect(q['response_type'], 'code');
      expect(q['redirect_uri'], GoogleAuth.redirectFor(ios));
      expect(q['scope'], 'openid email profile');
      expect(q['state'], 'st');
      expect(q['nonce'], 'nc');
      expect(q['code_challenge'], 'ch');
      expect(q['code_challenge_method'], 'S256');
      expect(q['hd'], '*');
      expect(q.containsKey('client_secret'), isFalse);
    });

    test('a typed address is passed on, otherwise the student picks the account', () {
      final typed = GoogleAuth.authorizeUri(clientId: ios, state: 's', nonceClaim: 'n', challenge: 'c', email: 'a@uni.edu.sa');
      expect(typed.queryParameters['login_hint'], 'a@uni.edu.sa');
      expect(typed.queryParameters.containsKey('prompt'), isFalse);
      final blank = GoogleAuth.authorizeUri(clientId: ios, state: 's', nonceClaim: 'n', challenge: 'c');
      expect(blank.queryParameters['prompt'], 'select_account');
      expect(blank.queryParameters.containsKey('login_hint'), isFalse);
    });
  });

  group('redirect', () {
    final back = GoogleAuth.redirectFor(ios);
    Matcher fails(String code) => throwsA(isA<GoogleAuthError>().having((e) => e.code, 'code', code));

    test('gives the code when the state matches', () {
      expect(GoogleAuth.codeFrom('$back?state=st&code=4%2Fabc', 'st'), '4/abc');
    });

    test('a redirect for another sign-in is refused', () {
      expect(() => GoogleAuth.codeFrom('$back?state=other&code=x', 'st'), fails('state_mismatch'));
      expect(() => GoogleAuth.codeFrom('$back?code=x', 'st'), fails('state_mismatch'));
    });

    test('a missing code is refused', () {
      expect(() => GoogleAuth.codeFrom('$back?state=st', 'st'), fails('no_code'));
      expect(() => GoogleAuth.codeFrom('$back?state=st&code=', 'st'), fails('no_code'));
    });

    test('declining on the Google page counts as cancelling', () {
      expect(() => GoogleAuth.codeFrom('$back?error=access_denied&state=st', 'st'),
          throwsA(isA<GoogleAuthError>().having((e) => e.cancelled, 'cancelled', isTrue)));
    });

    test('any other Google error is reported with its name', () {
      expect(() => GoogleAuth.codeFrom('$back?error=invalid_request&error_description=bad', 'st'), fails('google_invalid_request'));
    });
  });

  group('token answer', () {
    Matcher fails(String code) => throwsA(isA<GoogleAuthError>().having((e) => e.code, 'code', code));

    test('gives the id_token', () {
      expect(GoogleAuth.idTokenFrom(200, '{"id_token":"a.b.c","access_token":"x"}'), 'a.b.c');
    });

    test('an error, a missing token or a page that is not JSON is refused', () {
      expect(() => GoogleAuth.idTokenFrom(400, '{"error":"invalid_grant","error_description":"Bad Request"}'), fails('token_invalid_grant'));
      expect(() => GoogleAuth.idTokenFrom(200, '{"access_token":"x"}'), fails('token_200'));
      expect(() => GoogleAuth.idTokenFrom(502, '<html>'), fails('token_502'));
    });
  });

  group('messages', () {
    test('Google refusals have their own Arabic text', () {
      for (final code in ['NZ_GOOGLE_PERSONAL_ACCOUNT', 'NZ_GOOGLE_TOKEN_INVALID', 'NZ_GOOGLE_NOT_CONFIGURED']) {
        expect(googleErrorText(code), isNot('حدث خطأ، حاول مرة أخرى'), reason: code);
      }
    });

    test('the step is offered for the sign-in method the server calls google', () {
      expect(GoogleStep.methodId, 'google');
    });

    test('other codes read as everywhere else in the app', () {
      expect(googleErrorText('NZ_STAFF_NOT_ADDED'), contains('موظف'));
      expect(googleErrorText('NZ_NETWORK'), 'لا يوجد اتصال بالإنترنت');
    });
  });
}
