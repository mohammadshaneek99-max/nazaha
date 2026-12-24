import 'dart:convert';
import 'dart:math';

import 'package:crypto/crypto.dart';
import 'package:flutter/services.dart';
import 'package:http/http.dart' as http;

import '../config.dart';

class MsAuthError implements Exception {
  final String code;
  final String message;
  MsAuthError(this.code, this.message);
  bool get cancelled => code == 'cancelled';
  @override
  String toString() => '$code $message';
}

/// A one-time secret for a Microsoft sign-in. Microsoft is sent [claim] and puts it in the id_token;
/// the server is sent [secret] and checks the two belong together, so a copied token is useless alone.
class MsNonce {
  MsNonce._(this.secret, this.claim);

  factory MsNonce.create() {
    final secret = MsAuth.randomText(32);
    return MsNonce._(secret, base64UrlEncode(sha256.convert(ascii.encode(secret)).bytes).replaceAll('=', ''));
  }

  final String secret;
  final String claim;
}

/// Microsoft sign-in on iOS without a wrapper library: ASWebAuthenticationSession
/// returns the redirect and the code is exchanged for an id_token with PKCE.
class MsAuth {
  static const _ch = MethodChannel('nazaha/lock');

  static String randomText(int bytes) {
    final r = Random.secure();
    return base64UrlEncode(List<int>.generate(bytes, (_) => r.nextInt(256))).replaceAll('=', '');
  }

  /// [onStep] reports each stage for diagnostics.
  /// [email], when it was typed, is passed on so the student does not type it twice; the server trusts only the token.
  static Future<String> signIn({required String tenant, required String email, required MsNonce nonce, void Function(String step)? onStep}) async {
    final verifier = randomText(48);
    final challenge = base64UrlEncode(sha256.convert(ascii.encode(verifier)).bytes).replaceAll('=', '');
    final state = randomText(16);
    final authUrl = Uri.https('login.microsoftonline.com', '/$tenant/oauth2/v2.0/authorize', {
      'client_id': AppConfig.msClientId,
      'response_type': 'code',
      'redirect_uri': AppConfig.msRedirect,
      'response_mode': 'query',
      'scope': 'openid profile email',
      'state': state,
      'nonce': nonce.claim,
      'code_challenge': challenge,
      'code_challenge_method': 'S256',
      // Without a typed address let the student pick: the phone may remember somebody else's account.
      if (email.isNotEmpty) 'login_hint': email else 'prompt': 'select_account',
    });

    String? cb;
    try {
      cb = await _ch.invokeMethod<String>('webAuth', {
        'url': authUrl.toString(),
        'scheme': Uri.parse(AppConfig.msRedirect).scheme,
      });
    } on PlatformException catch (e) {
      throw MsAuthError(e.code == 'cancelled' ? 'cancelled' : 'web_${e.code}', e.message ?? '');
    }
    if (cb == null) throw MsAuthError('no_callback', '');
    onStep?.call('ms_callback');

    final q = Uri.parse(cb).queryParameters;
    if (q['error'] != null) throw MsAuthError('ms_${q['error']}', q['error_description'] ?? '');
    if (q['state'] != state) throw MsAuthError('state_mismatch', '');
    final code = q['code'];
    if (code == null || code.isEmpty) throw MsAuthError('no_code', '');

    http.Response res;
    try {
      res = await http.post(
        Uri.https('login.microsoftonline.com', '/$tenant/oauth2/v2.0/token'),
        headers: {'Content-Type': 'application/x-www-form-urlencoded'},
        body: {
          'client_id': AppConfig.msClientId,
          'grant_type': 'authorization_code',
          'code': code,
          'redirect_uri': AppConfig.msRedirect,
          'code_verifier': verifier,
          'scope': 'openid profile email',
        },
      ).timeout(const Duration(seconds: 20));
    } catch (e) {
      throw MsAuthError('token_network', e.runtimeType.toString());
    }
    Map<String, dynamic> j = {};
    try {
      j = Map<String, dynamic>.from(jsonDecode(res.body) as Map);
    } catch (_) {
      // A body that is not JSON fails the check below with the HTTP status.
    }
    final idToken = j['id_token'];
    if (res.statusCode != 200 || idToken is! String) {
      throw MsAuthError('token_${j['error'] ?? res.statusCode}', (j['error_description'] ?? '').toString());
    }
    return idToken;
  }
}
