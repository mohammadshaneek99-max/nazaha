import 'dart:convert';
import 'dart:io';

import 'package:crypto/crypto.dart';
import 'package:flutter/services.dart';
import 'package:flutter_appauth/flutter_appauth.dart';
import 'package:http/http.dart' as http;

import 'ms_auth.dart';

class GoogleAuthError implements Exception {
  final String code;
  final String message;
  GoogleAuthError(this.code, this.message);
  bool get cancelled => code == 'cancelled';
  bool get network => code == 'token_network';
  @override
  String toString() => '$code $message';
}

/// Google sign-in settings from nz_app_config. The client ids are public; an installed app has no secret.
class GoogleConfig {
  final bool enabled;
  final String iosClientId;
  final String androidClientId;

  const GoogleConfig({this.enabled = false, this.iosClientId = '', this.androidClientId = ''});

  static final _clientId = RegExp(r'^[0-9]+-[a-z0-9]+\.apps\.googleusercontent\.com$');

  /// Reads the `google` entry of the app config; malformed values are ignored rather than trusted.
  factory GoogleConfig.fromRemote(Object? appConfig) {
    final g = appConfig is Map ? appConfig['google'] : null;
    if (g is! Map) return const GoogleConfig();
    String id(Object? v) => v is String && _clientId.hasMatch(v) ? v : '';
    return GoogleConfig(
      enabled: g['enabled'] == true,
      iosClientId: id(g['ios_client_id']),
      androidClientId: id(g['android_client_id']),
    );
  }

  /// Empty when sign-in is switched off or this platform has no client yet.
  String clientId({required bool ios}) => !enabled ? '' : (ios ? iosClientId : androidClientId);
}

/// Sign-in with a Google Workspace account: authorization code with PKCE in the system browser.
/// iOS goes through the app's own ASWebAuthenticationSession bridge, as Microsoft does; Android through AppAuth.
class GoogleAuth {
  static const _ch = MethodChannel('nazaha/lock');
  static const _authorizeHost = 'accounts.google.com';
  static const _authorizePath = '/o/oauth2/v2/auth';
  static final _tokenEndpoint = Uri.https('oauth2.googleapis.com', '/token');
  static const _scopes = ['openid', 'email', 'profile'];

  /// The redirect Google accepts for an installed app without registering it: the client id reversed.
  static String redirectFor(String clientId) => '${clientId.split('.').reversed.join('.')}:/oauth2redirect';

  /// `hd=*` only narrows Google's account list to organisation accounts; the server trusts the token's claim.
  static Map<String, String> hints(String email) => {
        'hd': '*',
        if (email.isNotEmpty) 'login_hint': email else 'prompt': 'select_account',
      };

  static Uri authorizeUri({
    required String clientId,
    required String state,
    required String nonceClaim,
    required String challenge,
    String email = '',
  }) =>
      Uri.https(_authorizeHost, _authorizePath, {
        'client_id': clientId,
        'response_type': 'code',
        'redirect_uri': redirectFor(clientId),
        'scope': _scopes.join(' '),
        'state': state,
        'nonce': nonceClaim,
        'code_challenge': challenge,
        'code_challenge_method': 'S256',
        ...hints(email),
      });

  /// The authorization code from the redirect, or the reason there is none.
  static String codeFrom(String callback, String state) {
    final q = Uri.parse(callback).queryParameters;
    if (q['error'] == 'access_denied') throw GoogleAuthError('cancelled', '');
    if (q['error'] != null) throw GoogleAuthError('google_${q['error']}', q['error_description'] ?? '');
    if (q['state'] != state) throw GoogleAuthError('state_mismatch', '');
    final code = q['code'];
    if (code == null || code.isEmpty) throw GoogleAuthError('no_code', '');
    return code;
  }

  /// Returns the id_token. [email], when it was typed, saves the student typing it again.
  static Future<String> signIn({required String clientId, required MsNonce nonce, String email = ''}) =>
      Platform.isIOS ? _viaWebSession(clientId, nonce, email) : _viaAppAuth(clientId, nonce, email);

  static Future<String> _viaWebSession(String clientId, MsNonce nonce, String email) async {
    final verifier = MsAuth.randomText(48);
    final challenge = base64UrlEncode(sha256.convert(ascii.encode(verifier)).bytes).replaceAll('=', '');
    final state = MsAuth.randomText(16);
    final redirect = redirectFor(clientId);

    String? callback;
    try {
      callback = await _ch.invokeMethod<String>('webAuth', {
        'url': authorizeUri(clientId: clientId, state: state, nonceClaim: nonce.claim, challenge: challenge, email: email).toString(),
        'scheme': Uri.parse(redirect).scheme,
      });
    } on PlatformException catch (e) {
      throw GoogleAuthError(e.code == 'cancelled' ? 'cancelled' : 'web_${e.code}', e.message ?? '');
    }
    if (callback == null) throw GoogleAuthError('no_callback', '');
    final code = codeFrom(callback, state);

    http.Response res;
    try {
      res = await http.post(
        _tokenEndpoint,
        headers: {'Content-Type': 'application/x-www-form-urlencoded'},
        body: {
          'client_id': clientId,
          'grant_type': 'authorization_code',
          'code': code,
          'redirect_uri': redirect,
          'code_verifier': verifier,
        },
      ).timeout(const Duration(seconds: 20));
    } catch (e) {
      throw GoogleAuthError('token_network', e.runtimeType.toString());
    }
    return idTokenFrom(res.statusCode, res.body);
  }

  /// The id_token in the token endpoint's answer, or its error.
  static String idTokenFrom(int status, String body) {
    Map<String, dynamic> j = {};
    try {
      j = Map<String, dynamic>.from(jsonDecode(body) as Map);
    } catch (_) {
      // A body that is not JSON fails the check below with the HTTP status.
    }
    final idToken = j['id_token'];
    if (status != 200 || idToken is! String || idToken.isEmpty) {
      throw GoogleAuthError('token_${j['error'] ?? status}', (j['error_description'] ?? '').toString());
    }
    return idToken;
  }

  static Future<String> _viaAppAuth(String clientId, MsNonce nonce, String email) async {
    try {
      final result = await const FlutterAppAuth().authorizeAndExchangeCode(
        AuthorizationTokenRequest(
          clientId,
          redirectFor(clientId),
          serviceConfiguration: AuthorizationServiceConfiguration(
            authorizationEndpoint: Uri.https(_authorizeHost, _authorizePath).toString(),
            tokenEndpoint: _tokenEndpoint.toString(),
          ),
          scopes: _scopes,
          nonce: nonce.claim,
          loginHint: email.isEmpty ? null : email,
          promptValues: email.isEmpty ? const ['select_account'] : null,
          additionalParameters: const {'hd': '*'},
        ),
      );
      final idToken = result.idToken;
      if (idToken == null || idToken.isEmpty) throw GoogleAuthError('no_id_token', '');
      return idToken;
    } on FlutterAppAuthUserCancelledException {
      throw GoogleAuthError('cancelled', '');
    } on FlutterAppAuthPlatformException catch (e) {
      final d = e.platformErrorDetails;
      throw GoogleAuthError('${e.code} ${d.code ?? ''} ${d.error ?? ''}'.trim(), '${e.message ?? ''} ${d.errorDescription ?? ''}'.trim());
    }
  }
}
