import 'dart:async';

import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_localizations/flutter_localizations.dart';
import 'package:intl/date_symbol_data_local.dart';

import 'core/app_flow.dart';
import 'core/lock_bridge.dart';
import 'core/remote_config.dart';
import 'core/session_store.dart';
import 'ui/auth/login_screen.dart';
import 'ui/proctor/proctor_home.dart';
import 'ui/student/student_home.dart';
import 'ui/theme.dart';

Future<void> main() async {
  WidgetsFlutterBinding.ensureInitialized();
  registerScreens(
    login: () => const LoginScreen(),
    home: (s) => s.account.isStudent ? const StudentHome() : const ProctorHome(),
  );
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
