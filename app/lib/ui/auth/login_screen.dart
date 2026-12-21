import 'dart:async';
import 'dart:io';

import 'package:flutter/material.dart';
import 'package:flutter_appauth/flutter_appauth.dart';

import '../../config.dart';
import '../../core/api.dart';
import '../../core/device_meta.dart';
import '../../core/lock_bridge.dart';
import '../../core/ms_auth.dart';
import '../../core/remote_config.dart';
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

  @override
  void initState() {
    super.initState();
    _loadConfig();
  }

  Timer? _retry;
  int _tries = 0;

  @override
  void dispose() {
    _retry?.cancel();
    super.dispose();
  }

  /// زر «الدخول بحساب الجامعة» بيظهر بس إذا السيرفر مفعّله. إذا الطلب فشل (نت ضعيف) بنعيد كم مرة.
  Future<void> _loadConfig() async {
    final was = AppConfig.microsoftEnabled;
    final ok = await RemoteConfig.refresh();
    if (!mounted) return;
    if (AppConfig.microsoftEnabled != was) setState(() => _showForm = !AppConfig.microsoftEnabled);
    if (!ok && ++_tries < 6) _retry = Timer(const Duration(seconds: 3), _loadConfig);
  }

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

  /// تجربة بكبسة وحدة: حساب بالجامعة التجريبية، منفصل تماماً عن الجامعة الحقيقية.
  Future<void> _demoLogin(String role) async {
    setState(() => _busy = true);
    try {
      final res = await Api.instance.rpc('nz_demo_login', {'p_role': role, 'p_device': await deviceMeta()});
      await _done(Map<String, dynamic>.from(res as Map));
    } on ApiError catch (e) {
      if (mounted) showError(context, e);
    } finally {
      if (mounted) setState(() => _busy = false);
    }
  }

  /// سطر تشخيص للسيرفر (رمز الخطأ ونصه بس، بدون أي بيانات شخصية).
  void _log(String kind, [Map<String, dynamic> detail = const {}]) {
    Api.instance.rpc('nz_client_log', {'p_kind': kind, 'p_detail': detail}, const Duration(seconds: 6)).catchError((_) => null);
  }

  String _clip(Object? v) {
    final t = (v ?? '').toString();
    return t.length > 400 ? t.substring(0, 400) : t;
  }

  Future<void> _msFailed(String kind, String code, String message) async {
    _log(kind, {'code': _clip(code), 'message': _clip(message)});
    if (!mounted) return;
    await showDialog<void>(
      context: context,
      builder: (c) => AlertDialog(
        title: const Text('ما زبط الدخول بحساب الجامعة'),
        content: SingleChildScrollView(
          child: Text('صوّر هاي الشاشة وابعثها للدعم.\n\n$code\n${_clip(message)}', textDirection: TextDirection.ltr),
        ),
        actions: [TextButton(onPressed: () => Navigator.pop(c), child: const Text('تمام'))],
      ),
    );
  }

  Future<void> _microsoftLogin() async {
    setState(() => _busy = true);
    _log('ms_start', {'via': Platform.isIOS ? 'native' : 'appauth'});
    try {
      String? idToken;
      if (Platform.isIOS) {
        idToken = await MsAuth.signIn(onStep: _log).timeout(const Duration(minutes: 5));
      } else {
        final result = await FlutterAppAuth().authorizeAndExchangeCode(
          AuthorizationTokenRequest(
            AppConfig.msClientId,
            AppConfig.msRedirect,
            issuer: 'https://login.microsoftonline.com/${AppConfig.msTenant}/v2.0',
            scopes: const ['openid', 'profile', 'email'],
            promptValues: const ['select_account'],
          ),
        ).timeout(const Duration(minutes: 5));
        idToken = result.idToken;
      }
      if (idToken == null) throw ApiError('NZ_MS_TOKEN_INVALID');
      _log('ms_token_ok');
      final res = await Api.instance.function('nz-microsoft-login', {
        'id_token': idToken,
        'device': await deviceMeta(),
      });
      await _done(res);
    } on ApiError catch (e) {
      _log('ms_server_error', {'code': e.code});
      if (mounted) showError(context, e);
    } on MsAuthError catch (e) {
      if (e.cancelled) {
        _log('ms_cancelled');
      } else {
        await _msFailed('ms_auth_error', e.code, e.message);
      }
    } on FlutterAppAuthUserCancelledException {
      _log('ms_cancelled');
    } on FlutterAppAuthPlatformException catch (e) {
      final d = e.platformErrorDetails;
      await _msFailed('ms_auth_error', '${e.code} ${d.code ?? ''} ${d.error ?? ''}', '${e.message ?? ''} ${d.errorDescription ?? ''}');
    } on TimeoutException {
      await _msFailed('ms_timeout', 'timeout', 'ما رجع رد من صفحة Microsoft');
    } catch (e) {
      await _msFailed('ms_unknown_error', e.runtimeType.toString(), e.toString());
    } finally {
      if (mounted) setState(() => _busy = false);
    }
  }

  bool _hidePw = true;

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      body: Stack(children: [
        // خلفية كحلية علوية خفيفة
        Positioned.fill(
          child: DecoratedBox(
            decoration: BoxDecoration(
              gradient: LinearGradient(
                begin: Alignment.topCenter,
                end: Alignment.bottomCenter,
                colors: [Nz.navy, Nz.navySoft, Nz.surface, Nz.surface],
                stops: const [0, 0.30, 0.30, 1],
              ),
            ),
          ),
        ),
        SafeArea(
          child: LayoutBuilder(
            builder: (context, box) => SingleChildScrollView(
              keyboardDismissBehavior: ScrollViewKeyboardDismissBehavior.onDrag,
              padding: const EdgeInsets.symmetric(horizontal: 20),
              child: ConstrainedBox(
                constraints: BoxConstraints(minHeight: box.maxHeight),
                child: Column(children: [
                  const SizedBox(height: 28),
                  const FadeSlideIn(child: NzLogo(size: 104, glow: true)),
                  const SizedBox(height: 16),
                  const FadeSlideIn(
                    delayMs: 60,
                    child: Text('نزاهة', style: TextStyle(fontSize: 30, fontWeight: FontWeight.w800, color: Colors.white)),
                  ),
                  const SizedBox(height: 2),
                  const FadeSlideIn(
                    delayMs: 90,
                    child: Text('امتحانات بلا غش', style: TextStyle(color: Color(0xFFB9C3DC), fontSize: 15)),
                  ),
                  const SizedBox(height: 28),
                  FadeSlideIn(delayMs: 140, child: _card()),
                  const SizedBox(height: 20),
                  const Text('محمي ومشفّر بالكامل', style: TextStyle(color: Nz.gray, fontSize: 12.5)),
                  const SizedBox(height: 16),
                ]),
              ),
            ),
          ),
        ),
      ]),
    );
  }

  /// تجربة بكبسة وحدة: بنسخة demo، أو لما صاحب النظام يشغّلها من لوحته.
  List<Widget> _demo() => !AppConfig.showDemo
      ? const []
      : [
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
            Expanded(child: SecondaryButton('كدكتور', icon: Icons.badge_outlined, onPressed: _busy ? null : () => _demoLogin('proctor'))),
            const SizedBox(width: 10),
            Expanded(child: SecondaryButton('كطالب', icon: Icons.school_outlined, onPressed: _busy ? null : () => _demoLogin('student'))),
          ]),
          const SizedBox(height: 8),
        ];

  Widget _card() {
    return NzCard(
      padding: const EdgeInsets.fromLTRB(20, 24, 20, 12),
      child: Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
        const Text('تسجيل الدخول', style: TextStyle(fontSize: 20, fontWeight: FontWeight.w800)),
        const SizedBox(height: 4),
        const Text('ادخل بحسابك الجامعي', style: TextStyle(color: Nz.muted)),
        const SizedBox(height: 20),
        if (_showForm) ...[
          TextField(
            controller: _id,
            textInputAction: TextInputAction.next,
            autocorrect: false,
            decoration: const InputDecoration(
              labelText: 'الرقم الجامعي أو البريد',
              prefixIcon: Icon(Icons.person_outline_rounded),
            ),
          ),
          const SizedBox(height: 12),
          TextField(
            controller: _pw,
            obscureText: _hidePw,
            onSubmitted: (_) => _passwordLogin(),
            decoration: InputDecoration(
              labelText: 'كلمة المرور',
              prefixIcon: const Icon(Icons.lock_outline_rounded),
              suffixIcon: IconButton(
                icon: Icon(_hidePw ? Icons.visibility_outlined : Icons.visibility_off_outlined, color: Nz.muted),
                onPressed: () => setState(() => _hidePw = !_hidePw),
              ),
            ),
          ),
          const SizedBox(height: 20),
          PrimaryButton('دخول', busy: _busy, onPressed: _passwordLogin),
          const SizedBox(height: 4),
          TextButton(
            onPressed: () => Navigator.of(context).push(MaterialPageRoute(builder: (_) => const ActivateScreen())),
            child: const Text('أول مرة؟ فعّل حسابك', style: TextStyle(color: Nz.navy, fontWeight: FontWeight.w600)),
          ),
          ..._demo(),
          if (AppConfig.microsoftEnabled)
            TextButton(
              onPressed: () => setState(() => _showForm = false),
              child: const Text('الدخول بحساب الجامعة', style: TextStyle(color: Nz.muted)),
            ),
        ] else ...[
          PrimaryButton('الدخول بحساب الجامعة', icon: Icons.window_outlined, busy: _busy, onPressed: _microsoftLogin),
          const SizedBox(height: 4),
          TextButton(
            onPressed: () => setState(() => _showForm = true),
            child: const Text('الدخول بالرقم الجامعي', style: TextStyle(color: Nz.navy, fontWeight: FontWeight.w600)),
          ),
          ..._demo(),
        ],
      ]),
    );
  }
}
