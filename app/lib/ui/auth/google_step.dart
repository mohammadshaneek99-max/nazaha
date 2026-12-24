import 'dart:async';
import 'dart:io';

import 'package:flutter/material.dart';

import '../../core/api.dart';
import '../../core/client_log.dart';
import '../../core/device_meta.dart';
import '../../core/google_auth.dart';
import '../../core/ms_auth.dart';
import '../widgets.dart';
import 'login_steps.dart';

/// Arabic for what only the Google sign-in can answer; every other code reads as elsewhere in the app.
String googleErrorText(String code) {
  switch (code) {
    case 'NZ_GOOGLE_PERSONAL_ACCOUNT':
      return 'هذا حساب Google شخصي. ادخل بحساب جامعتك';
    case 'NZ_GOOGLE_TOKEN_INVALID':
      return 'تعذّر التحقق من حساب الجامعة. حاول مرة ثانية';
    case 'NZ_GOOGLE_NOT_CONFIGURED':
      return 'الدخول بحساب Google غير مفعّل بعد';
    default:
      return errorText(code);
  }
}

/// One tap for universities that sign in with Google Workspace.
class GoogleStep extends StatefulWidget {
  /// The university `login` value in nz_app_config that offers this step.
  static const methodId = 'google';

  /// Names the step on the button that opens it.
  static const label = 'الدخول بحساب Google الجامعي';

  /// The address the student already typed, or empty.
  final String email;

  /// Takes the server's answer to a successful sign-in and opens the app.
  final Future<void> Function(Map<String, dynamic> login) onSignedIn;

  const GoogleStep({super.key, this.email = '', required this.onSignedIn});

  @override
  State<GoogleStep> createState() => _GoogleStepState();
}

class _GoogleStepState extends State<GoogleStep> {
  bool _busy = false;

  /// Error code and message only; never personal data.
  void _log(String kind, [Map<String, dynamic> detail = const {}]) => ClientLog.send(kind, detail);

  Future<void> _failed(String kind, String code, String message) async {
    _log(kind, {'code': clipAddresses(code), 'message': clipAddresses(message)});
    if (mounted) await showMicrosoftFailure(context, code, message);
  }

  Future<void> _signIn() async {
    if (_busy) return;
    setState(() => _busy = true);
    try {
      // Read at the tap, so the owner can switch Google on or re-point it without a new build.
      final config = GoogleConfig.fromRemote(await Api.instance.rpc('nz_app_config'));
      final clientId = config.clientId(ios: Platform.isIOS);
      if (clientId.isEmpty) throw ApiError('NZ_GOOGLE_NOT_CONFIGURED');

      _log('google_start');
      final nonce = MsNonce.create();
      final idToken =
          await GoogleAuth.signIn(clientId: clientId, nonce: nonce, email: widget.email).timeout(const Duration(minutes: 5));
      _log('google_token_ok');
      final login = await Api.instance.function('nz-google-login', {
        'id_token': idToken,
        'nonce': nonce.secret,
        'device': await deviceMeta(),
      });
      await widget.onSignedIn(login);
    } on ApiError catch (e) {
      _log('google_server_error', {'code': e.code});
      if (mounted) showInfo(context, googleErrorText(e.code));
    } on GoogleAuthError catch (e) {
      if (e.cancelled) {
        _log('google_cancelled');
      } else if (e.network) {
        _log('google_auth_error', {'code': e.code});
        if (mounted) showInfo(context, errorText('NZ_NETWORK'));
      } else {
        await _failed('google_auth_error', e.code, e.message);
      }
    } on TimeoutException {
      await _failed('google_timeout', 'timeout', 'no reply from the Google page');
    } catch (e) {
      await _failed('google_unknown_error', e.runtimeType.toString(), e.toString());
    } finally {
      if (mounted) setState(() => _busy = false);
    }
  }

  @override
  Widget build(BuildContext context) =>
      PrimaryButton(GoogleStep.label, icon: Icons.school_outlined, busy: _busy, onPressed: _signIn);
}
