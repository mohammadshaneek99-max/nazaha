import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_localizations/flutter_localizations.dart';
import 'package:intl/date_symbol_data_local.dart';

import 'config.dart';
import 'core/api.dart';
import 'core/lock_bridge.dart';
import 'core/session_store.dart';
import 'ui/auth/login_screen.dart';
import 'ui/auth/permissions_screen.dart';
import 'ui/proctor/proctor_home.dart';
import 'ui/student/student_home.dart';
import 'ui/theme.dart';

final navKey = GlobalKey<NavigatorState>();

Future<void> main() async {
  WidgetsFlutterBinding.ensureInitialized();
  SystemChrome.setPreferredOrientations([DeviceOrientation.portraitUp]);
  await initializeDateFormatting('ar');
  final s = await SessionStore.instance.load();
  Widget home;
  if (s == null) {
    // منجيب إعداد «الدخول بحساب الجامعة» قبل ما تنرسم شاشة الدخول، عشان ما تطلع بشكل وتتبدّل لشكل ثاني.
    try {
      final r = await Api.instance.rpc('nz_app_config', const {}, const Duration(milliseconds: 2500));
      if (r is Map) AppConfig.applyRemote(Map<String, dynamic>.from(r));
    } catch (_) {}
    home = const LoginScreen();
  } else {
    await LockBridge.instance.configure(s.token);
    home = await homeFor(s);
  }
  runApp(NazahaApp(home: home));
}

/// الشاشة الأولى حسب الدور.
Future<Widget> homeFor(SessionData s) async {
  if (s.account.isStudent) {
    final done = await SessionStore.instance.permissionsDone;
    return done ? const StudentHome() : const PermissionsScreen();
  }
  return const ProctorHome();
}

/// تسجيل خروج من أي مكان (عند انتهاء الجلسة أو تسجيل الدخول من جهاز آخر).
Future<void> signOutToLogin() async {
  await LockBridge.instance.stopLock();
  await LockBridge.instance.clear();
  await SessionStore.instance.clear();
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
