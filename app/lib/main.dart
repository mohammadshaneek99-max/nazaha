import 'dart:async';

import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_localizations/flutter_localizations.dart';
import 'package:intl/date_symbol_data_local.dart';

import 'core/event_queue.dart';
import 'core/lock_bridge.dart';
import 'core/remote_config.dart';
import 'core/session_store.dart';
import 'ui/auth/login_screen.dart';
import 'ui/proctor/proctor_home.dart';
import 'ui/student/student_home.dart';
import 'ui/theme.dart';

final navKey = GlobalKey<NavigatorState>();

Future<void> main() async {
  WidgetsFlutterBinding.ensureInitialized();
  unawaited(SystemChrome.setPreferredOrientations([DeviceOrientation.portraitUp]));
  await initializeDateFormatting('ar');
  final s = await SessionStore.instance.load();
  Widget home;
  if (s == null) {
    // Loaded before the first frame, so the Microsoft button does not shift the login screen.
    await RemoteConfig.loadCached();
    await RemoteConfig.refresh(const Duration(milliseconds: 2500));
    home = const LoginScreen();
  } else {
    await LockBridge.instance.configure(s.token);
    home = await homeFor(s);
  }
  runApp(NazahaApp(home: home));
}

Future<Widget> homeFor(SessionData s) async => s.account.isStudent ? const StudentHome() : const ProctorHome();

bool _signingOut = false;

/// Also called when the session expires or the account signs in on another device.
Future<void> signOutToLogin() async {
  if (_signingOut) return;
  _signingOut = true;
  try {
    final account = SessionStore.instance.current?.account.id;
    await LockBridge.instance.stopLock();
    // Native events carry no owner: queue them under this account before the next one signs in.
    if (account != null) await EventQueue.instance.add(account, await LockBridge.instance.drainEvents());
    await LockBridge.instance.clear();
    await SessionStore.instance.clear();
  } finally {
    _signingOut = false;
  }
  navKey.currentState?.pushAndRemoveUntil(
    MaterialPageRoute(builder: (_) => const LoginScreen()),
    (_) => false,
  );
}

class NazahaApp extends StatelessWidget {
  final Widget home;
  const NazahaApp({super.key, required this.home});

  @override
  Widget build(BuildContext context) {
    return MaterialApp(
      navigatorKey: navKey,
      title: 'نزاهة',
      debugShowCheckedModeBanner: false,
      theme: Nz.theme(),
      scrollBehavior: const NzScrollBehavior(),
      locale: const Locale('ar'),
      supportedLocales: const [Locale('ar')],
      localizationsDelegates: const [
        GlobalMaterialLocalizations.delegate,
        GlobalWidgetsLocalizations.delegate,
        GlobalCupertinoLocalizations.delegate,
      ],
      home: home,
    );
  }
}
