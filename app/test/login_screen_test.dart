import 'dart:io';

import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:nazaha/config.dart';
import 'package:nazaha/ui/auth/login_screen.dart';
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

  Future<void> open(WidgetTester t, {Size size = const Size(393, 852), double textScale = 1}) async {
    t.view.physicalSize = size * 3;
    t.view.devicePixelRatio = 3;
    t.platformDispatcher.textScaleFactorTestValue = textScale;
    addTearDown(t.platformDispatcher.clearTextScaleFactorTestValue);
    addTearDown(t.view.reset);
    addTearDown(() {
      AppConfig.microsoftEnabled = false;
      AppConfig.demoButton = false;
    });
    await t.pumpWidget(MaterialApp(
      theme: Nz.theme(),
      home: const Directionality(textDirection: TextDirection.rtl, child: LoginScreen()),
    ));
    await t.pump(const Duration(seconds: 1));
  }

  testWidgets('Microsoft is one tap away, with no typing', (t) async {
    AppConfig.microsoftEnabled = true;
    await open(t);
    expect(find.text('الدخول بحساب مايكروسوفت'), findsOneWidget);
    expect(find.byType(TextField), findsNothing);
    await t.tap(find.text('طريقة ثانية للدخول'));
    await t.pump();
    await t.pump(const Duration(seconds: 1));
    expect(find.byType(TextField), findsOneWidget);
    await t.tap(find.text('رجوع لحساب مايكروسوفت'));
    await t.pump();
    await t.pump(const Duration(seconds: 1));
    expect(find.byType(TextField), findsNothing);
    await t.pumpWidget(const SizedBox());
    await t.pump(const Duration(seconds: 20));
  });

  testWidgets('the address step is shown when Microsoft is switched off', (t) async {
    await open(t);
    expect(find.text('الدخول بحساب مايكروسوفت'), findsNothing);
    expect(find.byType(TextField), findsOneWidget);
    await t.pumpWidget(const SizedBox());
    await t.pump(const Duration(seconds: 20));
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
    expect(t.getRect(find.byType(TextField)).bottom, lessThan((2556 - 1000) / 3));
    await t.pumpWidget(const SizedBox());
    await t.pump(const Duration(seconds: 20));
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
    await t.pumpWidget(const SizedBox());
    await t.pump(const Duration(seconds: 20));
  });

  testWidgets("Android's back button returns to the Microsoft step", (t) async {
    AppConfig.microsoftEnabled = true;
    await open(t);
    await t.tap(find.text('طريقة ثانية للدخول'));
    await t.pump();
    await t.pump(const Duration(seconds: 1));
    await t.state<NavigatorState>(find.byType(Navigator)).maybePop();
    await t.pump();
    await t.pump(const Duration(seconds: 1));
    expect(find.text('الدخول بحساب مايكروسوفت'), findsOneWidget);
    await t.pumpWidget(const SizedBox());
    await t.pump(const Duration(seconds: 20));
  });

  test('Arabic digits are sent as 0-9', () {
    expect(latinDigits('٢٠٢١٤٥٣'), '2021453');
    expect(latinDigits('۲۰۲۱ab9'), '2021ab9');
  });
}
