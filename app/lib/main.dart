import 'dart:async';

import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:intl/date_symbol_data_local.dart';

import 'core/app_flow.dart';
import 'core/lock_bridge.dart';
import 'core/remote_config.dart';
import 'core/session_store.dart';
import 'l10n/l10n.dart';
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
  await initializeDateFormatting();
  await AppLanguage.instance.load();
  unawaited(LockBridge.instance.setLanguage(AppLanguage.instance.locale.languageCode));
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

class NazahaApp extends StatefulWidget {
  final Widget home;
  const NazahaApp({super.key, required this.home});

  @override
  State<NazahaApp> createState() => _NazahaAppState();
}

class _NazahaAppState extends State<NazahaApp> with WidgetsBindingObserver {
  @override
  void initState() {
    super.initState();
    WidgetsBinding.instance.addObserver(this);
    AppLanguage.instance.addListener(_languageChanged);
  }

  @override
  void dispose() {
    AppLanguage.instance.removeListener(_languageChanged);
    WidgetsBinding.instance.removeObserver(this);
    super.dispose();
  }

  @override
  void didChangeLocales(List<Locale>? locales) => _languageChanged();

  /// Screens read their text from [tr] without depending on the locale, so each one is told to build again.
  void _languageChanged() {
    unawaited(LockBridge.instance.setLanguage(AppLanguage.instance.locale.languageCode));
    setState(() {});
    void rebuild(Element element) {
      element.markNeedsBuild();
      element.visitChildren(rebuild);
    }

    context.visitChildElements(rebuild);
  }

  @override
  Widget build(BuildContext context) {
    return MaterialApp(
      navigatorKey: navKey,
      onGenerateTitle: (_) => tr.appName,
      debugShowCheckedModeBanner: false,
      theme: Nz.theme(),
      scrollBehavior: const NzScrollBehavior(),
      locale: AppLanguage.instance.locale,
      supportedLocales: AppLocalizations.supportedLocales,
      localizationsDelegates: AppLocalizations.localizationsDelegates,
      home: widget.home,
    );
  }
}
