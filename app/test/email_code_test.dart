import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:nazaha/core/api.dart';
import 'package:nazaha/core/email_code.dart';
import 'package:nazaha/ui/auth/email_code_step.dart';
import 'package:nazaha/ui/theme.dart';
import 'package:nazaha/ui/widgets.dart';

void main() {
  const address = '20210001@uni.edu.jo';

  test('a pasted code is read whatever the mail app added around it', () {
    expect(EmailCode.digits('123456'), '123456');
    expect(EmailCode.digits(' 123 456 '), '123456');
    expect(EmailCode.digits('123-456'), '123456');
    expect(EmailCode.digits(latinDigits('١٢٣٤٥٦')), '123456');
    expect(EmailCode.digits(latinDigits('۱۲۳ ۴۵۶')), '123456');
    expect(EmailCode.digits('abc'), '');
  });

  test('a code is complete at exactly six digits', () {
    expect(EmailCode.isComplete('12345'), isFalse);
    expect(EmailCode.isComplete('123 456'), isTrue);
    expect(EmailCode.isComplete('1234567'), isFalse);
  });

  test('the resend link counts down, then offers a new code', () {
    expect(EmailCode.resendLabel(60), contains('60'));
    expect(EmailCode.resendLabel(1), contains('1'));
    expect(EmailCode.resendLabel(0), 'أرسل رمزاً جديداً');
    expect(EmailCode.resendLabel(-3), 'أرسل رمزاً جديداً');
  });

  test('every refusal has its own plain text', () {
    final texts = {
      for (final code in ['NZ_BAD_EMAIL_CODE', 'NZ_CODE_WAIT', 'NZ_MAIL_LIMIT', 'NZ_LOGIN_FAILED', 'NZ_RATE', 'NZ_NETWORK'])
        EmailCode.errorText(ApiError(code)),
    };
    expect(texts.length, 6);
    expect(EmailCode.errorText(ApiError('NZ_RATE')), errorText('NZ_RATE'));
    expect(EmailCode.errorText(StateError('x')), errorText('NZ_UNKNOWN'));
  });

  Future<void> open(
    WidgetTester t, {
    String? email,
    Future<void> Function(String email)? request,
    Future<Map<String, dynamic>> Function(String email, String code)? verify,
    Future<void> Function(Map<String, dynamic> login)? onSignedIn,
    VoidCallback? onOtherWay,
  }) async {
    t.view.physicalSize = const Size(390, 844) * 3;
    t.view.devicePixelRatio = 3;
    addTearDown(t.view.reset);
    await t.pumpWidget(MaterialApp(
      theme: Nz.theme(),
      home: Directionality(
        textDirection: TextDirection.rtl,
        child: Scaffold(
          body: SingleChildScrollView(
            padding: const EdgeInsets.all(24),
            child: EmailCodeStep(
              email: email,
              request: request ?? (_) async {},
              verify: verify ?? (_, __) async => {'token': 't'},
              onSignedIn: onSignedIn ?? (_) async {},
              onOtherWay: onOtherWay,
            ),
          ),
        ),
      ),
    ));
    await t.pump();
    await t.pump();
  }

  /// Unmounts the step so its countdown does not outlive the test.
  Future<void> close(WidgetTester t) => t.pumpWidget(const SizedBox());

  testWidgets('with an address from the step before, the code is requested at once', (t) async {
    final asked = <String>[];
    await open(t, email: ' 20210001@Uni.edu.jo ', request: (e) async => asked.add(e));
    expect(asked, [address]);
    expect(find.text(address), findsOneWidget);
    expect(find.text('دخول'), findsOneWidget);
    await close(t);
  });

  testWidgets('an empty address from the screen opens on the address field', (t) async {
    final asked = <String>[];
    await open(t, email: '', request: (e) async => asked.add(e));
    expect(asked, isEmpty);
    expect(find.text('أرسل الرمز'), findsOneWidget);
    expect(EmailCodeStep.methodId, 'email_code');
    await close(t);
  });

  testWidgets('without one, the student types it and nothing is sent for a broken address', (t) async {
    final asked = <String>[];
    var otherWay = 0;
    await open(t, request: (e) async => asked.add(e), onOtherWay: () => otherWay++);
    expect(find.text('أرسل الرمز'), findsOneWidget);
    await t.enterText(find.byType(TextField), 'not-an-address');
    await t.tap(find.text('أرسل الرمز'));
    await t.pump();
    expect(asked, isEmpty);
    expect(find.text('اكتب بريدك الجامعي كاملاً'), findsOneWidget);
    await t.enterText(find.byType(TextField), address);
    await t.tap(find.text('أرسل الرمز'));
    await t.pump();
    await t.pump();
    expect(asked, [address]);
    expect(find.text('اكتب بريدك الجامعي كاملاً'), findsNothing);
    await t.tap(find.text('تغيير البريد'));
    await t.pump();
    await t.tap(find.text('طريقة ثانية للدخول'));
    expect(otherWay, 1);
    await close(t);
  });

  testWidgets('a new code can be asked for only after a minute', (t) async {
    var asked = 0;
    await open(t, email: address, request: (_) async => asked++);
    expect(find.text(EmailCode.resendLabel(60)), findsOneWidget);
    await t.tap(find.text(EmailCode.resendLabel(60)));
    await t.pump();
    expect(asked, 1);
    await t.pump(const Duration(seconds: 30));
    expect(find.text(EmailCode.resendLabel(30)), findsOneWidget);
    await t.pump(const Duration(seconds: 30));
    await t.tap(find.text(EmailCode.resendLabel(0)));
    await t.pump();
    await t.pump();
    expect(asked, 2);
    expect(find.text(EmailCode.resendLabel(60)), findsOneWidget);
    await close(t);
  });

  testWidgets('six digits sign the student in, Arabic digits included', (t) async {
    final sent = <(String, String)>[];
    Map<String, dynamic>? login;
    await open(
      t,
      email: address,
      verify: (e, c) async {
        sent.add((e, c));
        return {'token': 'abc'};
      },
      onSignedIn: (r) async => login = r,
    );
    await t.enterText(find.byType(TextField), '١٢٣ ٤٥');
    await t.pump();
    expect(sent, isEmpty);
    await t.enterText(find.byType(TextField), '١٢٣ ٤٥٦');
    await t.pump();
    await t.pump();
    expect(sent, [(address, '123456')]);
    expect(login, {'token': 'abc'});
    await close(t);
  });

  testWidgets('an incomplete code is not sent; a wrong one says what to do', (t) async {
    var tries = 0;
    await open(t, email: address, verify: (_, __) async {
      tries++;
      throw ApiError('NZ_BAD_EMAIL_CODE');
    });
    await t.enterText(find.byType(TextField), '123');
    await t.tap(find.text('دخول'));
    await t.pump();
    expect(tries, 0);
    expect(find.text('اكتب الرمز كاملاً: 6 أرقام'), findsOneWidget);
    await t.enterText(find.byType(TextField), '123456');
    await t.pump();
    await t.pump();
    expect(tries, 1);
    expect(find.text(EmailCode.errorText(ApiError('NZ_BAD_EMAIL_CODE'))), findsOneWidget);
    await close(t);
  });

  testWidgets('asked too soon: the earlier code can still be typed', (t) async {
    await open(t, email: address, request: (_) async => throw ApiError('NZ_CODE_WAIT'));
    expect(find.text('دخول'), findsOneWidget);
    expect(find.text(EmailCode.errorText(ApiError('NZ_CODE_WAIT'))), findsOneWidget);
    await close(t);
  });

  testWidgets('when sending fails the student stays on the address with the reason', (t) async {
    await open(t, email: address, request: (_) async => throw ApiError('NZ_MAIL_LIMIT'));
    expect(find.text('أرسل الرمز'), findsOneWidget);
    expect(find.text(EmailCode.errorText(ApiError('NZ_MAIL_LIMIT'))), findsOneWidget);
    await close(t);
  });

  testWidgets('large text on a small phone does not overflow', (t) async {
    t.platformDispatcher.textScaleFactorTestValue = 2;
    addTearDown(t.platformDispatcher.clearTextScaleFactorTestValue);
    await open(t, email: address);
    t.view.physicalSize = const Size(320, 568) * 3;
    await t.pump();
    expect(t.takeException(), isNull);
    await close(t);
  });
}
