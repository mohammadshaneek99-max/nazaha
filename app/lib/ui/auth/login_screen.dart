import 'package:flutter/material.dart';
import 'package:flutter_appauth/flutter_appauth.dart';

import '../../config.dart';
import '../../core/api.dart';
import '../../core/device_meta.dart';
import '../../core/lock_bridge.dart';
import '../../core/session_store.dart';
import '../../main.dart';
import '../theme.dart';
import '../widgets.dart';
import 'activate_screen.dart';

class LoginScreen extends StatefulWidget {
  const LoginScreen({super.key});
  @override
  State<LoginScreen> createState() => _LoginScreenState();
}

class _LoginScreenState extends State<LoginScreen> {
  bool _showForm = !AppConfig.microsoftEnabled;
  bool _busy = false;
  final _id = TextEditingController();
  final _pw = TextEditingController();

  Future<void> _done(Map<String, dynamic> res) async {
    final s = await SessionStore.instance.saveLogin(res);
    await LockBridge.instance.configure(s.token);
    final next = await homeFor(s);
    if (!mounted) return;
    Navigator.of(context).pushAndRemoveUntil(MaterialPageRoute(builder: (_) => next), (_) => false);
  }

  Future<void> _passwordLogin() async {
    if (_id.text.trim().isEmpty || _pw.text.isEmpty) return;
    setState(() => _busy = true);
    try {
      final res = await Api.instance.rpc('nz_login', {
        'p_institution': AppConfig.institution,
        'p_identifier': _id.text.trim(),
        'p_password': _pw.text,
        'p_device': await deviceMeta(),
      });
      await _done(Map<String, dynamic>.from(res as Map));
    } on ApiError catch (e) {
      if (!mounted) return;
      if (e.code == 'NZ_NEEDS_ACTIVATION') {
        Navigator.of(context).push(MaterialPageRoute(builder: (_) => ActivateScreen(number: _id.text.trim())));
      } else {
        showError(context, e);
      }
    } finally {
      if (mounted) setState(() => _busy = false);
    }
  }

  Future<void> _microsoftLogin() async {
    setState(() => _busy = true);
    try {
      final result = await FlutterAppAuth().authorizeAndExchangeCode(
        AuthorizationTokenRequest(
          AppConfig.msClientId,
          AppConfig.msRedirect,
          issuer: 'https://login.microsoftonline.com/${AppConfig.msTenant}/v2.0',
          scopes: const ['openid', 'profile', 'email'],
          promptValues: const ['select_account'],
        ),
      );
      final idToken = result.idToken;
      if (idToken == null) throw ApiError('NZ_MS_TOKEN_INVALID');
      final res = await Api.instance.function('nz-microsoft-login', {
        'id_token': idToken,
        'device': await deviceMeta(),
      });
      await _done(res);
    } on ApiError catch (e) {
      if (mounted) showError(context, e);
    } catch (_) {
      // المستخدم أغلق نافذة Microsoft
    } finally {
      if (mounted) setState(() => _busy = false);
    }
  }

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      body: SafeArea(
        child: Padding(
          padding: const EdgeInsets.symmetric(horizontal: 24),
          child: Column(children: [
            const Spacer(flex: 2),
            const Icon(Icons.shield_outlined, size: 64, color: Nz.navy),
            const SizedBox(height: 12),
            const Text('نزاهة', style: TextStyle(fontSize: 32, fontWeight: FontWeight.w700, color: Nz.navy)),
            const SizedBox(height: 6),
            const Text('نظام نزاهة الامتحانات الجامعية', style: TextStyle(color: Nz.muted)),
            const Spacer(flex: 2),
            if (_showForm) ...[
              TextField(
                controller: _id,
                textInputAction: TextInputAction.next,
                keyboardType: TextInputType.text,
                decoration: const InputDecoration(labelText: 'الرقم الجامعي أو البريد'),
              ),
              const SizedBox(height: 12),
              TextField(
                controller: _pw,
                obscureText: true,
                onSubmitted: (_) => _passwordLogin(),
                decoration: const InputDecoration(labelText: 'كلمة المرور'),
              ),
              const SizedBox(height: 16),
              PrimaryButton('دخول', busy: _busy, onPressed: _passwordLogin),
              TextButton(
                onPressed: () => Navigator.of(context).push(MaterialPageRoute(builder: (_) => const ActivateScreen())),
                child: const Text('أول مرة؟ فعّل حسابك', style: TextStyle(color: Nz.muted)),
              ),
              if (AppConfig.microsoftEnabled)
                TextButton(
                  onPressed: () => setState(() => _showForm = false),
                  child: const Text('الدخول بحساب الجامعة', style: TextStyle(color: Nz.navy, fontWeight: FontWeight.w600)),
                ),
            ] else ...[
              PrimaryButton('الدخول بحساب الجامعة', icon: Icons.window_outlined, busy: _busy, onPressed: _microsoftLogin),
              const SizedBox(height: 8),
              TextButton(
                onPressed: () => setState(() => _showForm = true),
                child: const Text('الدخول بالرقم الجامعي', style: TextStyle(color: Nz.navy, fontWeight: FontWeight.w600)),
              ),
            ],
            const Spacer(),
          ]),
        ),
      ),
    );
  }
}
