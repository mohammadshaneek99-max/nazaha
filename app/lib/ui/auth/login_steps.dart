import 'package:flutter/material.dart';

import '../../config.dart';
import '../theme.dart';
import '../widgets.dart';

/// The three steps of the sign-in panel. Each is a plain column: the screen owns the state.

Widget _column(List<Widget> children) =>
    Column(mainAxisSize: MainAxisSize.min, crossAxisAlignment: CrossAxisAlignment.stretch, children: children);

/// University number or address with the Nazaha password.
class PasswordStep extends StatelessWidget {
  final TextEditingController id;
  final TextEditingController password;
  final bool hidePassword;
  final bool busy;
  final VoidCallback onTogglePassword;
  final VoidCallback onSubmit;
  final VoidCallback onActivate;
  final VoidCallback onUseEmail;
  final Widget demo;

  const PasswordStep({
    super.key,
    required this.id,
    required this.password,
    required this.hidePassword,
    required this.busy,
    required this.onTogglePassword,
    required this.onSubmit,
    required this.onActivate,
    required this.onUseEmail,
    required this.demo,
  });

  @override
  Widget build(BuildContext context) => _column([
        TextField(
          controller: id,
          textInputAction: TextInputAction.next,
          autocorrect: false,
          decoration: const InputDecoration(
            labelText: 'الرقم الجامعي أو البريد',
            prefixIcon: Icon(Icons.person_outline_rounded),
          ),
        ),
        const SizedBox(height: 12),
        TextField(
          controller: password,
          obscureText: hidePassword,
          onSubmitted: (_) => onSubmit(),
          decoration: InputDecoration(
            labelText: 'كلمة مرور نزاهة',
            prefixIcon: const Icon(Icons.lock_outline_rounded),
            suffixIcon: IconButton(
              tooltip: hidePassword ? 'إظهار كلمة المرور' : 'إخفاء كلمة المرور',
              icon: Icon(hidePassword ? Icons.visibility_outlined : Icons.visibility_off_outlined, color: Nz.muted),
              onPressed: onTogglePassword,
            ),
          ),
        ),
        const SizedBox(height: 20),
        PrimaryButton('دخول', busy: busy, onPressed: onSubmit),
        const SizedBox(height: 4),
        TextButton(
          onPressed: busy ? null : onActivate,
          child: const Text('أول مرة؟ فعّل حسابك', style: TextStyle(color: Nz.navy, fontWeight: FontWeight.w600)),
        ),
        demo,
        TextButton(
          onPressed: busy ? null : onUseEmail,
          child: const Text('الدخول بالبريد الجامعي', style: TextStyle(color: Nz.muted)),
        ),
      ]);
}

/// One tap for universities that sign in with Microsoft.
class MicrosoftStep extends StatelessWidget {
  final bool busy;
  final VoidCallback onSignIn;
  final VoidCallback onOtherWay;
  final Widget demo;

  const MicrosoftStep({super.key, required this.busy, required this.onSignIn, required this.onOtherWay, required this.demo});

  @override
  Widget build(BuildContext context) => _column([
        PrimaryButton('الدخول بحساب مايكروسوفت', icon: Icons.window_outlined, busy: busy, onPressed: onSignIn),
        const SizedBox(height: 4),
        TextButton(
          onPressed: busy ? null : onOtherWay,
          child: const Text('طريقة ثانية للدخول', style: TextStyle(color: Nz.muted)),
        ),
        demo,
      ]);
}

/// The university address, from which the server picks the way in.
class EmailStep extends StatelessWidget {
  final TextEditingController email;
  final bool busy;
  final VoidCallback onContinue;
  final VoidCallback onByNumber;

  /// Null when the Microsoft button is not offered.
  final VoidCallback? onBackToMicrosoft;
  final Widget demo;

  const EmailStep({
    super.key,
    required this.email,
    required this.busy,
    required this.onContinue,
    required this.onByNumber,
    required this.onBackToMicrosoft,
    required this.demo,
  });

  @override
  Widget build(BuildContext context) => _column([
        TextField(
          controller: email,
          keyboardType: TextInputType.emailAddress,
          textInputAction: TextInputAction.go,
          autofillHints: const [AutofillHints.email],
          autocorrect: false,
          textDirection: TextDirection.ltr,
          onSubmitted: (_) => busy ? null : onContinue(),
          decoration: const InputDecoration(
            labelText: 'البريد الجامعي',
            prefixIcon: Icon(Icons.alternate_email_rounded),
          ),
        ),
        const SizedBox(height: 16),
        PrimaryButton('متابعة', busy: busy, onPressed: onContinue),
        const SizedBox(height: 4),
        TextButton(
          onPressed: busy ? null : onByNumber,
          child: const Text('الدخول بالرقم الجامعي', style: TextStyle(color: Nz.navy, fontWeight: FontWeight.w600)),
        ),
        if (onBackToMicrosoft != null)
          TextButton(
            onPressed: busy ? null : onBackToMicrosoft,
            child: const Text('رجوع لحساب مايكروسوفت', style: TextStyle(color: Nz.muted)),
          ),
        demo,
      ]);
}

/// Demo accounts live in a separate institution and never touch real data.
class DemoButtons extends StatelessWidget {
  final bool busy;
  final void Function(String role) onPick;

  const DemoButtons({super.key, required this.busy, required this.onPick});

  @override
  Widget build(BuildContext context) => !AppConfig.showDemo
      ? const SizedBox.shrink()
      : _column([
          const SizedBox(height: 14),
          const Row(children: [
            Expanded(child: Divider()),
            Padding(
              padding: EdgeInsets.symmetric(horizontal: 10),
              child: Text('تجربة سريعة', style: TextStyle(color: Nz.muted, fontSize: 12.5)),
            ),
            Expanded(child: Divider()),
          ]),
          const SizedBox(height: 10),
          Row(children: [
            Expanded(child: SecondaryButton('كدكتور', icon: Icons.badge_outlined, onPressed: busy ? null : () => onPick('proctor'))),
            const SizedBox(width: 10),
            Expanded(child: SecondaryButton('كطالب', icon: Icons.school_outlined, onPressed: busy ? null : () => onPick('student'))),
          ]),
          const SizedBox(height: 8),
        ]);
}

/// Microsoft's messages can contain the address that was typed.
String clipAddresses(Object? v) {
  final t = (v ?? '').toString().replaceAll(RegExp(r'[^\s@<>"\x27]+@[^\s@<>"\x27]+'), '***');
  return t.length > 400 ? t.substring(0, 400) : t;
}

Future<void> showMicrosoftFailure(BuildContext context, String code, String message) => showDialog<void>(
      context: context,
      builder: (c) => AlertDialog(
        title: const Text('ما زبط الدخول بحساب الجامعة'),
        content: SingleChildScrollView(
          child: Column(mainAxisSize: MainAxisSize.min, crossAxisAlignment: CrossAxisAlignment.stretch, children: [
            const Text('صوّر هاي الشاشة وابعثها للدعم الفني في جامعتك.'),
            const SizedBox(height: 12),
            Text('$code\n${clipAddresses(message)}', textDirection: TextDirection.ltr, style: const TextStyle(color: Nz.muted, fontSize: 13)),
          ]),
        ),
        actions: [TextButton(onPressed: () => Navigator.pop(c), child: const Text('تمام'))],
      ),
    );
