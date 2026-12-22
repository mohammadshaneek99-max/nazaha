import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:nazaha/config.dart';
import 'package:nazaha/ui/auth/login_screen.dart';

void main() {
  Future<void> open(WidgetTester t) async {
    t.view.physicalSize = const Size(1179, 2556);
    t.view.devicePixelRatio = 3;
    addTearDown(t.view.reset);
    addTearDown(() => AppConfig.microsoftEnabled = false);
    await t.pumpWidget(const MaterialApp(home: LoginScreen()));
    await t.pump(const Duration(seconds: 1));
  }

  testWidgets('Microsoft is one tap away, with no typing', (t) async {
    AppConfig.microsoftEnabled = true;
    await open(t);
    expect(find.text('الدخول بحساب مايكروسوفت'), findsOneWidget);
    expect(find.byType(TextField), findsNothing);
    await t.tap(find.text('طريقة ثانية للدخول'));
    await t.pump(const Duration(seconds: 1));
    expect(find.byType(TextField), findsOneWidget);
    await t.tap(find.text('رجوع لحساب مايكروسوفت'));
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
}
