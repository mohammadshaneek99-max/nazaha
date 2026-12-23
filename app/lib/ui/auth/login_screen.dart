import 'dart:async';
import 'dart:io';
import 'dart:math' as math;

import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_appauth/flutter_appauth.dart';

import '../../config.dart';
import '../../core/api.dart';
import '../../core/device_meta.dart';
import '../../core/lock_bridge.dart';
import '../../core/login_route.dart';
import '../../core/ms_auth.dart';
import '../../core/remote_config.dart';
import '../../core/session_store.dart';
import '../../main.dart';
import '../shared/legal_screen.dart';
import '../theme.dart';
import '../widgets.dart';
import 'activate_screen.dart';

class LoginScreen extends StatefulWidget {
  const LoginScreen({super.key});
  @override
  State<LoginScreen> createState() => _LoginScreenState();
}

class _LoginScreenState extends State<LoginScreen> {
  final _email = TextEditingController();
  final _id = TextEditingController();
  final _pw = TextEditingController();
  Timer? _retry;
  int _tries = 0;

  /// The number-and-password form is open for this university.
  LoginRoute? _form;

  /// The address step, for universities the Microsoft button does not cover.
  bool _otherWay = false;
  bool _busy = false;
  bool _hidePw = true;

  @override
  void initState() {
    super.initState();
    _loadConfig();
  }

  @override
  void dispose() {
    _retry?.cancel();
    _email.dispose();
    _id.dispose();
    _pw.dispose();
    super.dispose();
  }

  /// Retried: on a weak connection the demo buttons and sign-in settings would otherwise never load.
  Future<void> _loadConfig() async {
    final hadMicrosoft = AppConfig.microsoftEnabled;
    final ok = await RemoteConfig.refresh();
    if (!mounted) return;
    setState(() {
      // The address field must not vanish under a student who is typing in it.
      if (!hadMicrosoft && _email.text.isNotEmpty) _otherWay = true;
    });
    if (!ok && ++_tries < 6) _retry = Timer(const Duration(seconds: 3), _loadConfig);
  }

  Future<void> _done(Map<String, dynamic> res) async {
    final s = await SessionStore.instance.saveLogin(res);
    await LockBridge.instance.configure(s.token);
    final next = await homeFor(s);
    if (!mounted) return;
    Navigator.of(context).pushAndRemoveUntil(MaterialPageRoute(builder: (_) => next), (_) => false);
  }

  /// Finds the student's university from the address and opens its way of signing in.
  Future<void> _continue() async {
    final email = _email.text.trim();
    if (!LoginRoute.isEmail(email)) {
      showInfo(context, 'اكتب بريدك الجامعي كامل');
      return;
    }
    FocusScope.of(context).unfocus();
    setState(() => _busy = true);
    try {
      final route = await LoginRoute.of(email);
      if (!mounted) return;
      if (route.method == LoginMethod.microsoft && AppConfig.microsoftEnabled) {
        await _microsoftLogin(route, email);
      } else {
        setState(() {
          _form = route;
          _id.text = email;
        });
      }
    } on UniversityNotJoined catch (e) {
      if (mounted) showInfo(context, e.message);
    } catch (e) {
      if (mounted) showError(context, e);
    } finally {
      if (mounted) setState(() => _busy = false);
    }
  }

  /// Student numbers repeat between universities, so the student says which one first.
  Future<void> _byNumber() async {
    final all = AppConfig.universities;
    if (all.length < 2) {
      setState(() => _form = all.isEmpty
          ? LoginRoute.byNumber()
          : LoginRoute.byNumber(institution: all.first.code, name: all.first.name));
      return;
    }
    final picked = await showModalBottomSheet<({String code, String name, bool microsoft})>(
      context: context,
      showDragHandle: true,
      isScrollControlled: true,
      builder: (c) => SafeArea(
        child: ConstrainedBox(
          constraints: BoxConstraints(maxHeight: MediaQuery.sizeOf(c).height * 0.7),
          child: ListView(shrinkWrap: true, children: [
            const Padding(
              padding: EdgeInsets.fromLTRB(24, 0, 24, 8),
              child: Text('اختار جامعتك', style: TextStyle(fontSize: 18, fontWeight: FontWeight.w700)),
            ),
            for (final u in all) ListTile(title: Text(u.name), onTap: () => Navigator.pop(c, u)),
          ]),
        ),
      ),
    );
    if (picked != null && mounted) {
      setState(() => _form = LoginRoute.byNumber(institution: picked.code, name: picked.name));
    }
  }

  Future<void> _passwordLogin() async {
    final route = _form;
    // The keyboard's "done" key can still fire while a sign-in is running.
    if (route == null || _busy) return;
    if (_identifier.isEmpty || _pw.text.isEmpty) {
      showInfo(context, 'اكتب رقمك الجامعي وكلمة المرور');
      return;
    }
    setState(() => _busy = true);
    try {
      final res = await Api.instance.rpc('nz_login', {
        'p_institution': route.institution,
        'p_identifier': _identifier,
        'p_password': _pw.text,
        'p_device': await deviceMeta(),
      });
      await _done(Map<String, dynamic>.from(res as Map));
    } catch (e) {
      if (!mounted) return;
      if (e is ApiError && e.code == 'NZ_NEEDS_ACTIVATION') {
        _activate(route);
      } else {
        showError(context, e);
      }
    } finally {
      if (mounted) setState(() => _busy = false);
    }
  }

  /// Activation takes the student number only, never an address.
  void _activate(LoginRoute route) {
    if (AppConfig.microsoftEnabled && AppConfig.universities.any((u) => u.code == route.institution && u.microsoft)) {
      showInfo(context, 'طلاب جامعتك بيدخلوا بحساب مايكروسوفت، بدون تفعيل');
      setState(() {
        _form = null;
        _otherWay = false;
      });
      return;
    }
    final number = RegExp(r'^\d+$').hasMatch(_identifier) ? _identifier : null;
    Navigator.of(context)
        .push(MaterialPageRoute(builder: (_) => ActivateScreen(number: number, institution: route.institution)));
  }

  String get _identifier => latinDigits(_id.text.trim());

  Future<void> _demoLogin(String role) async {
    setState(() => _busy = true);
    try {
      final res = await Api.instance.rpc('nz_demo_login', {'p_role': role, 'p_device': await deviceMeta()});
      await _done(Map<String, dynamic>.from(res as Map));
    } catch (e) {
      if (mounted) showError(context, e);
    } finally {
      if (mounted) setState(() => _busy = false);
    }
  }

  /// Error code and message only; never personal data.
  void _log(String kind, [Map<String, dynamic> detail = const {}]) {
    Api.instance.rpc('nz_client_log', {'p_kind': kind, 'p_detail': detail}, const Duration(seconds: 6)).catchError((_) => null);
  }

  String _clip(Object? v) {
    // Microsoft's messages can contain the address that was typed.
    final t = (v ?? '').toString().replaceAll(RegExp(r'[^\s@<>"\x27]+@[^\s@<>"\x27]+'), '***');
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
          child: Column(mainAxisSize: MainAxisSize.min, crossAxisAlignment: CrossAxisAlignment.stretch, children: [
            const Text('صوّر هاي الشاشة وابعثها للدعم الفني في جامعتك.'),
            const SizedBox(height: 12),
            Text('$code\n${_clip(message)}', textDirection: TextDirection.ltr, style: const TextStyle(color: Nz.muted, fontSize: 13)),
          ]),
        ),
        actions: [TextButton(onPressed: () => Navigator.pop(c), child: const Text('تمام'))],
      ),
    );
  }

  Future<void> _microsoftLogin(LoginRoute route, [String email = '']) async {
    if (!_busy) setState(() => _busy = true);
    _log('ms_start', {'via': Platform.isIOS ? 'native' : 'appauth'});
    try {
      String? idToken;
      if (Platform.isIOS) {
        idToken = await MsAuth.signIn(tenant: route.tenant, email: email, onStep: _log).timeout(const Duration(minutes: 5));
      } else {
        final result = await const FlutterAppAuth().authorizeAndExchangeCode(
          AuthorizationTokenRequest(
            AppConfig.msClientId,
            AppConfig.msRedirect,
            issuer: 'https://login.microsoftonline.com/${route.tenant}/v2.0',
            scopes: const ['openid', 'profile', 'email'],
            loginHint: email.isEmpty ? null : email,
            promptValues: email.isEmpty ? const ['select_account'] : null,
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
      } else if (e.code == 'token_network') {
        _log('ms_auth_error', {'code': e.code});
        if (mounted) showError(context, ApiError('NZ_NETWORK', network: true));
      } else {
        await _msFailed('ms_auth_error', e.code, e.message);
      }
    } on FlutterAppAuthUserCancelledException {
      _log('ms_cancelled');
    } on FlutterAppAuthPlatformException catch (e) {
      final d = e.platformErrorDetails;
      await _msFailed('ms_auth_error', '${e.code} ${d.code ?? ''} ${d.error ?? ''}', '${e.message ?? ''} ${d.errorDescription ?? ''}');
    } on TimeoutException {
      await _msFailed('ms_timeout', 'timeout', 'no reply from the Microsoft page');
    } catch (e) {
      await _msFailed('ms_unknown_error', e.runtimeType.toString(), e.toString());
    } finally {
      if (mounted) setState(() => _busy = false);
    }
  }

  /// The header takes whatever height the form leaves free, so the keyboard shrinks it and the form
  /// never slides over the logo.
  @override
  Widget build(BuildContext context) {
    final firstStep = _form == null && !(_otherWay && AppConfig.microsoftEnabled);
    return PopScope(
      canPop: firstStep,
      // Android's back button returns to the previous step.
      onPopInvokedWithResult: (didPop, _) {
        if (didPop || _busy) return;
        setState(() {
          if (_form == null) _otherWay = false;
          _form = null;
        });
      },
      child: AnnotatedRegion<SystemUiOverlayStyle>(
        value: SystemUiOverlayStyle.light.copyWith(
          systemNavigationBarColor: Colors.white,
          systemNavigationBarIconBrightness: Brightness.dark,
        ),
        child: Scaffold(
          // Shows only behind the keyboard's rounded corners, where the panel should seem to go on.
          backgroundColor: MediaQuery.viewInsetsOf(context).bottom > 0 ? Colors.white : Nz.navy,
          body: ColoredBox(
            color: Nz.navy,
            child: LayoutBuilder(
              builder: (context, box) {
                final top = MediaQuery.paddingOf(context).top;
                return Column(children: [
                  const Expanded(child: _Header()),
                  ConstrainedBox(
                    constraints: BoxConstraints(maxHeight: math.max(0.0, box.maxHeight - top - _Header.minHeight)),
                    child: FadeSlideIn(delayMs: 100, child: _panel()),
                  ),
                ]);
              },
            ),
          ),
        ),
      ),
    );
  }

  Widget _panel() => DecoratedBox(
        decoration: const BoxDecoration(
          color: Colors.white,
          borderRadius: BorderRadius.vertical(top: Radius.circular(28)),
        ),
        child: SingleChildScrollView(
          physics: const ClampingScrollPhysics(),
          padding: EdgeInsets.fromLTRB(24, 28, 24, 12 + MediaQuery.paddingOf(context).bottom),
          child: AnimatedSize(
            duration: const Duration(milliseconds: 240),
            curve: Curves.easeOutCubic,
            alignment: Alignment.topCenter,
            child: Column(mainAxisSize: MainAxisSize.min, crossAxisAlignment: CrossAxisAlignment.stretch, children: [
              ..._fields(),
              const SizedBox(height: 4),
              TextButton(
                onPressed: () => Navigator.of(context)
                    .push(MaterialPageRoute(builder: (_) => const LegalScreen(kind: LegalKind.privacy))),
                child: const Text('بدخولك بتوافق على سياسة الخصوصية', style: TextStyle(color: Nz.muted, fontSize: 12.5)),
              ),
            ]),
          ),
        ),
      );

  /// Demo accounts live in a separate institution and never touch real data.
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

  List<Widget> _fields() => [
        const Text('تسجيل الدخول', style: TextStyle(fontSize: 24, fontWeight: FontWeight.w800)),
        const SizedBox(height: 2),
        Text(_form?.name ?? 'ادخل بحسابك الجامعي', style: const TextStyle(color: Nz.muted, fontSize: 15)),
        const SizedBox(height: 24),
        if (_form != null) ...[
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
              labelText: 'كلمة مرور نزاهة',
              prefixIcon: const Icon(Icons.lock_outline_rounded),
              suffixIcon: IconButton(
                tooltip: _hidePw ? 'إظهار كلمة المرور' : 'إخفاء كلمة المرور',
                icon: Icon(_hidePw ? Icons.visibility_outlined : Icons.visibility_off_outlined, color: Nz.muted),
                onPressed: () => setState(() => _hidePw = !_hidePw),
              ),
            ),
          ),
          const SizedBox(height: 20),
          PrimaryButton('دخول', busy: _busy, onPressed: _passwordLogin),
          const SizedBox(height: 4),
          TextButton(
            onPressed: _busy ? null : () => _activate(_form!),
            child: const Text('أول مرة؟ فعّل حسابك', style: TextStyle(color: Nz.navy, fontWeight: FontWeight.w600)),
          ),
          ..._demo(),
          TextButton(
            onPressed: _busy ? null : () => setState(() => _form = null),
            child: const Text('الدخول بالبريد الجامعي', style: TextStyle(color: Nz.muted)),
          ),
        ] else if (AppConfig.microsoftEnabled && !_otherWay) ...[
          PrimaryButton(
            'الدخول بحساب مايكروسوفت',
            icon: Icons.window_outlined,
            busy: _busy,
            onPressed: () => _microsoftLogin(LoginRoute.microsoft()),
          ),
          const SizedBox(height: 4),
          TextButton(
            onPressed: _busy ? null : () => setState(() => _otherWay = true),
            child: const Text('طريقة ثانية للدخول', style: TextStyle(color: Nz.muted)),
          ),
          ..._demo(),
        ] else ...[
          TextField(
            controller: _email,
            keyboardType: TextInputType.emailAddress,
            textInputAction: TextInputAction.go,
            autofillHints: const [AutofillHints.email],
            autocorrect: false,
            textDirection: TextDirection.ltr,
            onSubmitted: (_) => _busy ? null : _continue(),
            decoration: const InputDecoration(
              labelText: 'البريد الجامعي',
              prefixIcon: Icon(Icons.alternate_email_rounded),
            ),
          ),
          const SizedBox(height: 16),
          PrimaryButton('متابعة', busy: _busy, onPressed: _continue),
          const SizedBox(height: 4),
          TextButton(
            onPressed: _busy ? null : _byNumber,
            child: const Text('الدخول بالرقم الجامعي', style: TextStyle(color: Nz.navy, fontWeight: FontWeight.w600)),
          ),
          if (AppConfig.microsoftEnabled)
            TextButton(
              onPressed: _busy ? null : () => setState(() => _otherWay = false),
              child: const Text('رجوع لحساب مايكروسوفت', style: TextStyle(color: Nz.muted)),
            ),
          ..._demo(),
        ],
      ];
}

/// Logo and name on blue. Beside each other when the keyboard leaves little room.
class _Header extends StatelessWidget {
  static const minHeight = 84.0;

  const _Header();

  static const _name = TextStyle(fontWeight: FontWeight.w800, color: Colors.white, height: 1.25);

  @override
  Widget build(BuildContext context) => ClipRect(
        child: Stack(fit: StackFit.expand, children: [
          // The shield from the logo, large and faint.
          const Positioned(
            top: -70,
            left: -110,
            child: Icon(Icons.shield_outlined, size: 460, color: Color(0xFF16254B)),
          ),
          SafeArea(
            bottom: false,
            child: LayoutBuilder(
              builder: (context, box) => FittedBox(
                // While the keyboard slides in, the outgoing layout shrinks with the space it has.
                fit: BoxFit.scaleDown,
                child: AnimatedSwitcher(
                  duration: const Duration(milliseconds: 220),
                  child: box.maxHeight < 230
                      ? Row(
                          key: const ValueKey('compact'),
                          mainAxisSize: MainAxisSize.min,
                          children: [
                            const NzLogo(size: 48),
                            const SizedBox(width: 14),
                            Text('نزاهة', style: _name.copyWith(fontSize: 24)),
                          ],
                        )
                      : Column(
                          key: const ValueKey('full'),
                          mainAxisSize: MainAxisSize.min,
                          children: [
                            const NzLogo(size: 112),
                            const SizedBox(height: 18),
                            Text('نزاهة', style: _name.copyWith(fontSize: 34)),
                            const SizedBox(height: 2),
                            const Text('امتحانات بلا غش', style: TextStyle(color: Color(0xFFB9C3DC), fontSize: 16)),
                          ],
                        ),
                ),
              ),
            ),
          ),
        ]),
      );
}
