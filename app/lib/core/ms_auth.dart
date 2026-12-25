import 'dart:convert';
import 'dart:io';
import 'dart:math';

import 'package:crypto/crypto.dart';
import 'package:flutter/services.dart';
import 'package:flutter_appauth/flutter_appauth.dart';
import 'package:http/http.dart' as http;

import '../config.dart';

class MsAuthError implements Exception {
  final String code;
  final String message;

  /// What the phone reported about a cancelled attempt: how long it lasted and the system's own code.
  final Map<String, dynamic> detail;
  MsAuthError(this.code, this.message, [this.detail = const {}]);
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

/// Microsoft sign-in for any university. The `organizations` authority takes every work or school
/// account and refuses personal ones; the server reads the university from the token it is sent.
class MsAuth {
  static const _ch = MethodChannel('nazaha/lock');
  static const _host = 'login.microsoftonline.com';
  static const _scopes = ['openid', 'profile', 'email'];

  static final authorizeEndpoint = Uri.https(_host, '/organizations/oauth2/v2.0/authorize');
  static final tokenEndpoint = Uri.https(_host, '/organizations/oauth2/v2.0/token');

  static String randomText(int bytes) {
    final r = Random.secure();
    return base64UrlEncode(List<int>.generate(bytes, (_) => r.nextInt(256))).replaceAll('=', '');
  }

  static String _challengeFor(String verifier) =>
      base64UrlEncode(sha256.convert(ascii.encode(verifier)).bytes).replaceAll('=', '');

  /// The Microsoft page the student is sent to.
  /// [email], when it was typed, is passed on so the student does not type it twice; the server trusts only the token.
  static Uri authorizeUri({required String state, required String nonceClaim, required String verifier, String email = ''}) =>
      authorizeEndpoint.replace(queryParameters: {
        'client_id': AppConfig.msClientId,
        'response_type': 'code',
        'redirect_uri': AppConfig.msRedirect,
        'response_mode': 'query',
        'scope': _scopes.join(' '),
        'state': state,
        'nonce': nonceClaim,
        'code_challenge': _challengeFor(verifier),
        'code_challenge_method': 'S256',
        // Without a typed address let the student pick: the phone may remember somebody else's account.
        if (email.isNotEmpty) 'login_hint': email else 'prompt': 'select_account',
      });

  /// Returns the id_token. [onStep] reports each stage for diagnostics.
  static Future<String> signIn({required MsNonce nonce, String email = '', void Function(String step)? onStep}) =>
      Platform.isIOS ? _signInWebSession(nonce, email, onStep) : _signInAppAuth(nonce, email);

  /// Closes a sign-in page nobody is waiting for any more.
  static Future<void> abandon() async {
    if (Platform.isIOS) await _ch.invokeMethod<void>('cancelWebAuth');
  }

  static Future<String> _signInAppAuth(MsNonce nonce, String email) async {
    try {
      final result = await const FlutterAppAuth().authorizeAndExchangeCode(
        AuthorizationTokenRequest(
          AppConfig.msClientId,
          AppConfig.msRedirect,
          // Named endpoints, not discovery: the shared authority's issuer is a template no token matches.
          serviceConfiguration: AuthorizationServiceConfiguration(
            authorizationEndpoint: authorizeEndpoint.toString(),
            tokenEndpoint: tokenEndpoint.toString(),
          ),
          scopes: _scopes,
          nonce: nonce.claim,
          loginHint: email.isEmpty ? null : email,
          promptValues: email.isEmpty ? const ['select_account'] : null,
        ),
      );
      final idToken = result.idToken;
      if (idToken == null) throw MsAuthError('no_id_token', '');
      return idToken;
    } on FlutterAppAuthUserCancelledException {
      throw MsAuthError('cancelled', '');
    } on FlutterAppAuthPlatformException catch (e) {
      final d = e.platformErrorDetails;
      throw MsAuthError('${e.code} ${d.code ?? ''} ${d.error ?? ''}', '${e.message ?? ''} ${d.errorDescription ?? ''}');
    }
  }

  /// iOS without a wrapper library: ASWebAuthenticationSession returns the redirect and the code is
  /// exchanged for an id_token with PKCE.
  static Future<String> _signInWebSession(MsNonce nonce, String email, void Function(String step)? onStep) async {
    final verifier = randomText(48);
    final state = randomText(16);
    final authUrl = authorizeUri(state: state, nonceClaim: nonce.claim, verifier: verifier, email: email);

    String? cb;
    try {
      cb = await _ch.invokeMethod<String>('webAuth', {
        'url': authUrl.toString(),
        'scheme': Uri.parse(AppConfig.msRedirect).scheme,
      });
    } on PlatformException catch (e) {
      final d = e.details;
      throw MsAuthError(e.code == 'cancelled' ? 'cancelled' : 'web_${e.code}', e.message ?? '',
          d is Map ? d.map((k, v) => MapEntry('$k', v)) : const {});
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
        tokenEndpoint,
        headers: {'Content-Type': 'application/x-www-form-urlencoded'},
        body: {
          'client_id': AppConfig.msClientId,
          'grant_type': 'authorization_code',
          'code': code,
          'redirect_uri': AppConfig.msRedirect,
          'code_verifier': verifier,
          'scope': _scopes.join(' '),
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
