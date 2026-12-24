import 'dart:convert';

import 'package:crypto/crypto.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:nazaha/config.dart';
import 'package:nazaha/core/ms_auth.dart';

void main() {
  test('the claim sent to Microsoft is the hash of the secret sent to the server', () {
    final n = MsNonce.create();
    final expected = base64UrlEncode(sha256.convert(ascii.encode(n.secret)).bytes).replaceAll('=', '');
    expect(n.claim, expected);
    expect(n.claim, isNot(n.secret));
    // The server refuses secrets shorter than 32 characters.
    expect(n.secret.length, greaterThanOrEqualTo(32));
    expect(RegExp(r'^[A-Za-z0-9_-]+$').hasMatch(n.secret), isTrue);
    expect(RegExp(r'^[A-Za-z0-9_-]{43}$').hasMatch(n.claim), isTrue);
  });

  test('every sign-in gets its own secret', () {
    expect(MsNonce.create().secret, isNot(MsNonce.create().secret));
  });

  test('Microsoft is opened for any university, not one tenant', () {
    const authority = 'https://login.microsoftonline.com/organizations/oauth2/v2.0';
    expect(MsAuth.tokenEndpoint.toString(), '$authority/token');
    final u = MsAuth.authorizeUri(state: 'st', nonceClaim: 'nc', verifier: 'v' * 64);
    expect(u.toString().split('?').first, '$authority/authorize');
    final q = u.queryParameters;
    expect(q['client_id'], AppConfig.msClientId);
    expect(q['redirect_uri'], 'jo.nazaha://auth');
    expect((q['response_type'], q['scope'], q['state'], q['nonce']), ('code', 'openid profile email', 'st', 'nc'));
    final challenge = base64UrlEncode(sha256.convert(ascii.encode('v' * 64)).bytes).replaceAll('=', '');
    expect((q['code_challenge_method'], q['code_challenge']), ('S256', challenge));
    // The phone may remember somebody else's account, so the student picks.
    expect((q['prompt'], q.containsKey('login_hint')), ('select_account', false));
  });

  test('a typed address is passed on instead of the account picker', () {
    final q = MsAuth.authorizeUri(state: 's', nonceClaim: 'n', verifier: 'v', email: 's1@uni.edu.sa').queryParameters;
    expect((q['login_hint'], q.containsKey('prompt')), ('s1@uni.edu.sa', false));
  });
}
