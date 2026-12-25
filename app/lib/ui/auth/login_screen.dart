import 'dart:async';
import 'dart:io';
import 'dart:math' as math;

import 'package:flutter/material.dart';
import 'package:flutter/services.dart';

import '../../config.dart';
import '../../core/api.dart';
import '../../core/app_flow.dart';
import '../../core/client_log.dart';
import '../../core/device_meta.dart';
import '../../core/lock_bridge.dart';
import '../../core/login_route.dart';
import '../../core/ms_auth.dart';
import '../../core/remote_config.dart';
import '../../core/session_store.dart';
import '../../l10n/l10n.dart';
import '../shared/legal_screen.dart';
import '../theme.dart';
import '../widgets.dart';
import 'activate_screen.dart';
import 'login_header.dart';
import 'login_steps.dart';
import 'secondary_methods.dart';

class LoginScreen extends StatefulWidget {
  /// Null takes [secondaryMethods]; tests pass their own.
  final List<SecondaryMethod>? methods;

  const LoginScreen({super.key, this.methods});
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

  /// A step from [secondaryMethods] is open.
  SecondaryMethod? _method;

  /// The address step, for universities the Microsoft button does not cover.
  bool _otherWay = false;
  bool _busy = false;
  bool _msOpen = false;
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
      showInfo(context, tr.typeFullEmail);
      return;
    }
    FocusScope.of(context).unfocus();
    setState(() => _busy = true);
    try {
      final route = await LoginRoute.of(email);
      if (!mounted) return;
      final step = (widget.methods ?? secondaryMethods).where((m) => m.id == route.methodId).firstOrNull;
      if (route.method == LoginMethod.microsoft && AppConfig.microsoftEnabled) {
        await _microsoftLogin(email);
      } else if (step != null) {
        setState(() => _method = step);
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
    if (all.isEmpty) {
      showInfo(context, tr.loginNoUniversities);
      _retry?.cancel();
      _tries = 0;
      unawaited(_loadConfig());
      return;
    }
    if (all.length == 1) {
      setState(() => _form = LoginRoute.byNumber(institution: all.first.code, name: all.first.name));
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
            Padding(
              padding: const EdgeInsets.fromLTRB(24, 0, 24, 8),
              child: Text(tr.loginChooseUniversity, style: const TextStyle(fontSize: 18, fontWeight: FontWeight.w700)),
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
      showInfo(context, tr.loginTypeNumberAndPassword);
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
      showInfo(context, tr.loginNoActivationNeeded);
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
    ClientLog.send(kind, detail);
  }

  Future<void> _msFailed(String kind, String code, String message) async {
    _log(kind, {'code': clipAddresses(code), 'message': clipAddresses(message)});
    if (mounted) await showMicrosoftFailure(context, code, message);
  }

  Future<void> _microsoftLogin([String email = '']) async {
    // A second page would close the first one.
    if (_msOpen) return;
    _msOpen = true;
    if (!_busy) setState(() => _busy = true);
    _log('ms_start', {'via': Platform.isIOS ? 'native' : 'appauth'});
    try {
      final nonce = MsNonce.create();
      final idToken = await MsAuth.signIn(nonce: nonce, email: email, onStep: _log).timeout(const Duration(minutes: 5));
      _log('ms_token_ok');
      final res = await Api.instance.function('nz-microsoft-login', {
        'id_token': idToken,
        'nonce': nonce.secret,
        'device': await deviceMeta(),
      });
      await _done(res);
    } on ApiError catch (e) {
      _log('ms_server_error', {'code': e.code});
      if (mounted) showError(context, e);
    } on MsAuthError catch (e) {
      if (e.cancelled) {
        _log('ms_cancelled', e.detail);
        if (mounted) showInfo(context, tr.loginNotCompleted);
      } else if (e.code == 'token_network') {
        _log('ms_auth_error', {'code': e.code});
        if (mounted) showError(context, ApiError('NZ_NETWORK', network: true));
      } else {
        await _msFailed('ms_auth_error', e.code, e.message);
      }
    } on TimeoutException {
      unawaited(MsAuth.abandon());
      await _msFailed('ms_timeout', 'timeout', 'no reply from the Microsoft page');
    } catch (e) {
      await _msFailed('ms_unknown_error', e.runtimeType.toString(), e.toString());
    } finally {
      _msOpen = false;
      if (mounted) setState(() => _busy = false);
    }
  }

  List<SecondaryMethod> get _methods => offeredMethods(widget.methods ?? secondaryMethods, AppConfig.loginMethods);

  /// The header takes whatever height the form leaves free, so the keyboard shrinks it and the form
  /// never slides over the logo.
  @override
  Widget build(BuildContext context) {
    final firstStep = _form == null && _method == null && !(_otherWay && AppConfig.microsoftEnabled);
    return PopScope(
      canPop: firstStep,
      // Android's back button returns to the previous step.
      onPopInvokedWithResult: (didPop, _) {
        if (didPop || _busy) return;
        setState(() {
          if (_form == null && _method == null) _otherWay = false;
          _form = null;
          _method = null;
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
                  const Expanded(child: LoginHeader()),
                  ConstrainedBox(
                    constraints: BoxConstraints(maxHeight: math.max(0.0, box.maxHeight - top - LoginHeader.minHeight)),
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
                child: Text(tr.loginAgreePrivacy, style: const TextStyle(color: Nz.muted, fontSize: 12.5)),
              ),
            ]),
          ),
        ),
      );

  /// One sentence under the heading: what this step asks for.
  String get _hint {
    if (_form != null) return _form!.name ?? tr.loginHintPassword;
    if (_method != null) return _method!.label;
    if (AppConfig.microsoftEnabled && !_otherWay) return tr.loginHintMicrosoft;
    return tr.loginHintEmail;
  }

  List<Widget> _fields() => [
        Text(tr.loginTitle, style: const TextStyle(fontSize: 24, fontWeight: FontWeight.w800)),
        const SizedBox(height: 2),
        Text(_hint, style: const TextStyle(color: Nz.muted, fontSize: 15)),
        const SizedBox(height: 24),
        if (_form != null)
          PasswordStep(
            id: _id,
            password: _pw,
            hidePassword: _hidePw,
            busy: _busy,
            onTogglePassword: () => setState(() => _hidePw = !_hidePw),
            onSubmit: _passwordLogin,
            onActivate: () => _activate(_form!),
            onUseEmail: () => setState(() => _form = null),
            demo: _demo,
          )
        else if (_method != null)
          SecondaryStep(
            method: _method!,
            host: SecondaryHost(email: _email.text.trim(), onSignedIn: _done),
            onBack: () => setState(() => _method = null),
          )
        else if (AppConfig.microsoftEnabled && !_otherWay)
          MicrosoftStep(
            busy: _busy,
            onSignIn: _microsoftLogin,
            onOtherWay: () => setState(() => _otherWay = true),
            demo: _demo,
          )
        else
          EmailStep(
            email: _email,
            busy: _busy,
            onContinue: _continue,
            onByNumber: _byNumber,
            methods: _methods,
            onMethod: (m) => setState(() => _method = m),
            onBackToMicrosoft: AppConfig.microsoftEnabled ? () => setState(() => _otherWay = false) : null,
            demo: _demo,
          ),
      ];

  Widget get _demo => DemoButtons(busy: _busy, onPick: _demoLogin);
}
