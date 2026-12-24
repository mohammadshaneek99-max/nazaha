import 'dart:io';

import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:nazaha/config.dart';
import 'package:nazaha/ui/auth/login_screen.dart';
import 'package:nazaha/ui/auth/secondary_methods.dart';
import 'package:nazaha/ui/theme.dart';
import 'package:nazaha/ui/widgets.dart';

void main() {
  // The default test font is far wider and taller than the real one.
  setUpAll(() async {
    final font = FontLoader('Plex');
    for (final w in ['Regular', 'Medium', 'SemiBold', 'Bold']) {
      final bytes = File('assets/fonts/IBMPlexSansArabic-$w.ttf').readAsBytesSync();
      font.addFont(Future.value(ByteData.view(bytes.buffer)));
    }
    await font.load();
  });

  Future<void> open(WidgetTester t,
      {Size size = const Size(390, 844), double textScale = 1, List<SecondaryMethod>? methods}) async {
    t.view.physicalSize = size * 3;
    t.view.devicePixelRatio = 3;
    t.platformDispatcher.textScaleFactorTestValue = textScale;
    addTearDown(t.platformDispatcher.clearTextScaleFactorTestValue);
    addTearDown(t.view.reset);
    addTearDown(() {
      AppConfig.microsoftEnabled = false;
      AppConfig.demoButton = false;
      AppConfig.universities = const [];
      AppConfig.loginMethods = const {};
    });
    await t.pumpWidget(MaterialApp(
      theme: Nz.theme(),
      home: Directionality(textDirection: TextDirection.rtl, child: LoginScreen(methods: methods)),
    ));
    await t.pump(const Duration(seconds: 1));
  }

  Future<void> close(WidgetTester t) async {
    await t.pumpWidget(const SizedBox());
    await t.pump(const Duration(seconds: 20));
  }

  Future<void> tap(WidgetTester t, String label) async {
    await t.tap(find.text(label));
    await t.pump();
    await t.pump(const Duration(seconds: 1));
  }

  testWidgets('the first screen is one university button, with no typing', (t) async {
    AppConfig.microsoftEnabled = true;
    await open(t);
    expect(find.byType(PrimaryButton), findsOneWidget);
    expect(find.text('الدخول بحساب الجامعة'), findsOneWidget);
    expect(find.byType(TextField), findsNothing);
    expect(find.byType(SecondaryButton), findsNothing);
    expect(t.takeException(), isNull);
    await tap(t, 'طريقة ثانية للدخول');
    expect(find.byType(TextField), findsOneWidget);
    await tap(t, 'رجوع للدخول بحساب الجامعة');
    expect(find.byType(TextField), findsNothing);
    await close(t);
  });

  testWidgets('demo buttons appear only when the server switches them on', (t) async {
    AppConfig.microsoftEnabled = true;
    AppConfig.demoButton = true;
    await open(t);
    expect(find.byType(SecondaryButton), findsNWidgets(2));
    await close(t);
  });

  testWidgets('a secondary method shows only while a joined university uses it', (t) async {
    AppConfig.microsoftEnabled = true;
    final methods = [
      SecondaryMethod(id: 'code', label: 'رمز على البريد', build: (_, host) => Text('step ${host.email}')),
      SecondaryMethod(id: 'unused', label: 'غير مستعملة', build: (_, _) => const SizedBox()),
    ];
    await open(t, methods: methods);
    await tap(t, 'طريقة ثانية للدخول');
    expect(find.text('رمز على البريد'), findsNothing);
    await close(t);

    AppConfig.microsoftEnabled = true;
    AppConfig.applyRemote({
      'universities': [
        {'code': 'aa', 'name': 'جامعة أ', 'login': 'code'},
        {'code': 'bb', 'name': 'جامعة ب', 'login': 'not_in_this_build'},
      ],
    });
    await open(t, methods: methods);
    await tap(t, 'طريقة ثانية للدخول');
    expect(find.text('غير مستعملة'), findsNothing);
    await t.enterText(find.byType(TextField), 's1@aa.edu');
    await tap(t, 'رمز على البريد');
    expect(find.text('step s1@aa.edu'), findsOneWidget);
    await tap(t, 'رجوع');
    expect(find.byType(TextField), findsOneWidget);
    await close(t);
  });

  testWidgets('signing in by number needs the list of universities', (t) async {
    await open(t);
    await tap(t, 'الدخول بالرقم الجامعي');
    expect(find.text('كلمة مرور نزاهة'), findsNothing);
    expect(find.textContaining('قائمة الجامعات'), findsOneWidget);
    await close(t);

    AppConfig.applyRemote({
      'universities': [
        {'code': 'aa', 'name': 'جامعة أ', 'login': 'password'},
      ],
    });
    await open(t);
    await tap(t, 'الدخول بالرقم الجامعي');
    expect(find.text('جامعة أ'), findsOneWidget);
    expect(find.text('كلمة مرور نزاهة'), findsOneWidget);
    await close(t);
  });

  testWidgets('the address step is shown when Microsoft is switched off', (t) async {
    await open(t);
    expect(find.text('الدخول بحساب الجامعة'), findsNothing);
    expect(find.byType(TextField), findsOneWidget);
    await close(t);
  });

  testWidgets('the logo stays above the form with the keyboard open and when dragged', (t) async {
    await open(t);
    double logo() => t.getRect(find.byType(NzLogo)).bottom;
    double form() => t.getRect(find.text('تسجيل الدخول')).top;
    expect(logo(), lessThan(form()));
    final before = logo();
    final g = await t.startGesture(const Offset(180, 200));
    await g.moveBy(const Offset(0, 200));
    await t.pump(const Duration(milliseconds: 100));
    expect(logo(), before);
    await g.up();
    t.view.viewInsets = const FakeViewPadding(bottom: 1000);
    await t.pump();
    await t.pump(const Duration(seconds: 1));
    expect(logo(), lessThan(form()));
    expect(t.getRect(find.byType(TextField)).bottom, lessThan((2532 - 1000) / 3));
    await close(t);
  });

  testWidgets('a small phone with large text and the demo buttons has no overflow', (t) async {
    AppConfig.demoButton = true;
    await open(t, size: const Size(320, 568), textScale: 2);
    expect(t.takeException(), isNull);
    t.view.viewInsets = const FakeViewPadding(bottom: 260 * 3);
    await t.pump();
    await t.pump(const Duration(seconds: 1));
    expect(t.takeException(), isNull);
    expect(t.getRect(find.byType(NzLogo)).height, greaterThan(20));
    await close(t);
  });

  testWidgets("Android's back button returns to the Microsoft step", (t) async {
    AppConfig.microsoftEnabled = true;
    await open(t);
    await tap(t, 'طريقة ثانية للدخول');
    await t.state<NavigatorState>(find.byType(Navigator)).maybePop();
    await t.pump();
    await t.pump(const Duration(seconds: 1));
    expect(find.text('الدخول بحساب الجامعة'), findsOneWidget);
    await close(t);
  });

  test('Arabic digits are sent as 0-9', () {
    expect(latinDigits('٢٠٢١٤٥٣'), '2021453');
    expect(latinDigits('۲۰۲۱ab9'), '2021ab9');
  });
}
