import 'dart:async';

import 'package:flutter/material.dart';
import 'package:flutter/services.dart';

import '../../core/api.dart';
import '../../core/email_code.dart';
import '../../core/login_route.dart';
import '../../l10n/l10n.dart';
import '../theme.dart';
import '../widgets.dart';

/// Sign-in step for universities whose route says `email_code`: the student gets a six-digit code
/// at the university address and types it. Holds its own state; the screen supplies what happens
/// after sign-in.
class EmailCodeStep extends StatefulWidget {
  /// The university `login` value in nz_app_config that offers this step.
  static const methodId = 'email_code';

  /// Names the step on the button that opens it.
  static String get label => tr.emailCodeSignIn;

  /// The address typed on the step before. With a complete one, the code is requested as the step opens.
  final String? email;

  /// Receives the server's sign-in result, the same map every other sign-in hands over.
  final Future<void> Function(Map<String, dynamic> login) onSignedIn;

  /// Null hides the link back to the other ways of signing in.
  final VoidCallback? onOtherWay;

  final Future<void> Function(String email) request;
  final Future<Map<String, dynamic>> Function(String email, String code) verify;

  const EmailCodeStep({
    super.key,
    this.email,
    required this.onSignedIn,
    this.onOtherWay,
    this.request = EmailCode.request,
    this.verify = EmailCode.verify,
  });

  @override
  State<EmailCodeStep> createState() => _EmailCodeStepState();
}

class _EmailCodeStepState extends State<EmailCodeStep> {
  late final _email = TextEditingController(text: widget.email);
  final _code = TextEditingController();
  final _codeFocus = FocusNode();
  Timer? _ticker;

  /// The address the last code went to; null while the student is still typing the address.
  String? _sentTo;
  int _waitLeft = 0;
  bool _busy = false;
  String? _error;

  @override
  void initState() {
    super.initState();
    if (LoginRoute.isEmail(_email.text.trim())) {
      WidgetsBinding.instance.addPostFrameCallback((_) => _send());
    }
  }

  @override
  void dispose() {
    _ticker?.cancel();
    _email.dispose();
    _code.dispose();
    _codeFocus.dispose();
    super.dispose();
  }

  void _startWait() {
    _ticker?.cancel();
    _waitLeft = EmailCode.resendAfter.inSeconds;
    _ticker = Timer.periodic(const Duration(seconds: 1), (t) {
      if (--_waitLeft <= 0) t.cancel();
      if (mounted) setState(() {});
    });
  }

  Future<void> _send() async {
    final email = _email.text.trim().toLowerCase();
    if (_busy || _waitLeft > 0 && email == _sentTo) return;
    if (!LoginRoute.isEmail(email)) {
      setState(() => _error = tr.typeFullEmail);
      return;
    }
    setState(() {
      _busy = true;
      _error = null;
    });
    String? error;
    var sent = true;
    try {
      await widget.request(email);
    } catch (e) {
      error = EmailCode.errorText(e);
      // A code from a moment ago is still on its way; the student can type that one.
      sent = e is ApiError && e.code == 'NZ_CODE_WAIT';
    }
    if (!mounted) return;
    setState(() {
      _busy = false;
      _error = error;
      if (!sent) return;
      _sentTo = email;
      _code.clear();
      _startWait();
    });
    if (sent) _codeFocus.requestFocus();
  }

  Future<void> _verify() async {
    final email = _sentTo;
    final code = EmailCode.digits(latinDigits(_code.text));
    if (email == null || _busy) return;
    if (code.length != EmailCode.length) {
      setState(() => _error = tr.emailCodeTypeAll(EmailCode.length));
      return;
    }
    setState(() {
      _busy = true;
      _error = null;
    });
    try {
      await widget.onSignedIn(await widget.verify(email, code));
    } catch (e) {
      if (mounted) setState(() => _error = EmailCode.errorText(e));
    } finally {
      if (mounted) setState(() => _busy = false);
    }
  }

  void _changeAddress() {
    _ticker?.cancel();
    setState(() {
      _sentTo = null;
      _waitLeft = 0;
      _error = null;
      _code.clear();
    });
  }

  @override
  Widget build(BuildContext context) => Column(
        mainAxisSize: MainAxisSize.min,
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: _sentTo == null ? _addressFields() : _codeFields(_sentTo!),
      );

  List<Widget> _addressFields() => [
        Text(tr.emailCodeIntro(EmailCode.length),
            style: const TextStyle(color: Nz.muted, fontSize: 15, height: 1.5)),
        const SizedBox(height: 16),
        TextField(
          controller: _email,
          keyboardType: TextInputType.emailAddress,
          textInputAction: TextInputAction.send,
          autofillHints: const [AutofillHints.email],
          autocorrect: false,
          textDirection: TextDirection.ltr,
          onSubmitted: (_) => _send(),
          decoration: InputDecoration(
            labelText: tr.universityEmail,
            prefixIcon: const Icon(Icons.alternate_email_rounded),
          ),
        ),
        _errorLine(),
        const SizedBox(height: 16),
        PrimaryButton(tr.emailCodeSend, busy: _busy, onPressed: _send),
        if (widget.onOtherWay != null) ...[
          const SizedBox(height: 4),
          TextButton(
            onPressed: _busy ? null : widget.onOtherWay,
            child: Text(tr.loginOtherWay, style: const TextStyle(color: Nz.muted)),
          ),
        ],
      ];

  List<Widget> _codeFields(String email) => [
        Text(tr.emailCodeTypeSentTo, style: const TextStyle(color: Nz.muted, fontSize: 15)),
        Text(email,
            textDirection: TextDirection.ltr,
            // Read left to right, but placed on the side where the line above starts.
            textAlign: Directionality.of(context) == TextDirection.rtl ? TextAlign.right : TextAlign.left,
            style: const TextStyle(fontSize: 15, fontWeight: FontWeight.w600)),
        const SizedBox(height: 16),
        TextField(
          controller: _code,
          focusNode: _codeFocus,
          keyboardType: TextInputType.number,
          textInputAction: TextInputAction.done,
          autofillHints: const [AutofillHints.oneTimeCode],
          autocorrect: false,
          enableSuggestions: false,
          textDirection: TextDirection.ltr,
          textAlign: TextAlign.center,
          style: const TextStyle(fontSize: 24, fontWeight: FontWeight.w600, letterSpacing: 6),
          inputFormatters: [
            FilteringTextInputFormatter.allow(RegExp('[0-9\u0660-\u0669\u06F0-\u06F9 -]')),
            LengthLimitingTextInputFormatter(12),
          ],
          onChanged: (v) {
            if (EmailCode.isComplete(latinDigits(v))) _verify();
          },
          onSubmitted: (_) => _verify(),
          decoration: InputDecoration(labelText: tr.emailCodeLabel, counterText: ''),
        ),
        _errorLine(),
        const SizedBox(height: 6),
        Text(tr.emailCodeValidFor(EmailCode.validMinutes),
            style: const TextStyle(color: Nz.muted, fontSize: 13, height: 1.5)),
        const SizedBox(height: 16),
        PrimaryButton(tr.signIn, busy: _busy, onPressed: _verify),
        const SizedBox(height: 4),
        TextButton(
          onPressed: _busy || _waitLeft > 0 ? null : _send,
          child: Text(EmailCode.resendLabel(_waitLeft), style: const TextStyle(fontWeight: FontWeight.w600)),
        ),
        TextButton(
          onPressed: _busy ? null : _changeAddress,
          child: Text(tr.emailCodeChangeEmail, style: const TextStyle(color: Nz.muted)),
        ),
      ];

  /// Announced by screen readers as soon as it appears.
  Widget _errorLine() => _error == null
      ? const SizedBox.shrink()
      : Padding(
          padding: const EdgeInsets.only(top: 8),
          child: Semantics(
            liveRegion: true,
            child: Text(_error!, style: const TextStyle(color: Nz.red, fontSize: 14, height: 1.4)),
          ),
        );
}
