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

/// دخول Microsoft على الآيفون بدون مكتبات وسيطة:
/// نافذة النظام (ASWebAuthenticationSession) بترجّع رابط العودة، وإحنا منبدّل الرمز بـ id_token مباشرة (PKCE).
class MsAuth {
  static const _ch = MethodChannel('nazaha/lock');

  static String _rand(int bytes) {
    final r = Random.secure();
    return base64UrlEncode(List<int>.generate(bytes, (_) => r.nextInt(256))).replaceAll('=', '');
  }

  /// بيرجّع id_token. onStep بيبلّغ عن كل مرحلة عشان التشخيص.
  static Future<String> signIn({void Function(String step)? onStep}) async {
    final tenant = AppConfig.msTenant;
    final verifier = _rand(48);
    final challenge = base64UrlEncode(sha256.convert(ascii.encode(verifier)).bytes).replaceAll('=', '');
    final state = _rand(16);
    final authUrl = Uri.https('login.microsoftonline.com', '/$tenant/oauth2/v2.0/authorize', {
      'client_id': AppConfig.msClientId,
      'response_type': 'code',
      'redirect_uri': AppConfig.msRedirect,
      'response_mode': 'query',
      'scope': 'openid profile email',
      'state': state,
      'code_challenge': challenge,
      'code_challenge_method': 'S256',
      'prompt': 'select_account',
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
    } catch (_) {}
    final idToken = j['id_token'];
    if (res.statusCode != 200 || idToken is! String) {
      throw MsAuthError('token_${j['error'] ?? res.statusCode}', (j['error_description'] ?? '').toString());
    }
    return idToken;
  }
}
