import 'dart:convert';

import 'package:crypto/crypto.dart';
import 'package:flutter_test/flutter_test.dart';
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
}
