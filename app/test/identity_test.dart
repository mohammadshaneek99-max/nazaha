import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:nazaha/core/proctor_controller.dart';
import 'package:nazaha/ui/proctor/no_device_screen.dart';
import 'package:nazaha/ui/proctor/scan_screen.dart';

class _FakeController extends ProctorController {
  _FakeController() : super('s1');
  final confirmed = <bool>[];
  final noDevice = <String>[];
  bool fail = false;

  @override
  Future<void> confirmIdentity(String accountId, {required bool match}) async {
    if (fail) throw Exception('offline');
    confirmed.add(match);
  }

  @override
  Future<Map<String, dynamic>> findStudent(String number) async =>
      {'full_name': 'سارة الطالبة', 'university_number': number, 'faculty': 'الهندسة'};

  @override
  Future<void> markNoDevice(String number, String reason) async => noDevice.add(number);
}

const _student = {
  'account_id': 'a1', 'full_name': 'محمد الطالب', 'university_number': '2021453', 'identity_ok': false,
};

Future<void> _open(WidgetTester t, Widget screen) async {
  t.view.physicalSize = const Size(1179, 2556);
  t.view.devicePixelRatio = 3;
  addTearDown(t.view.reset);
  await t.pumpWidget(MaterialApp(
    home: Directionality(textDirection: TextDirection.rtl, child: screen),
  ));
  await t.pump(const Duration(seconds: 1));
}

void main() {
  test('a server without the identity field does not mark the hall as unchecked', () {
    final s = HallStudent.fromJson({'account_id': '1', 'full_name': 'x', 'ble_id': 1, 'status': 'locked'});
    expect(s.identityOk, isTrue);
    expect(s.newPhone, isFalse);
  });

  testWidgets('the phone check appears only after the face is matched', (t) async {
    final c = _FakeController();
    await _open(t, StudentFoundScreen(controller: c, student: _student));
    expect(find.text('افحص'), findsNothing);
    await t.tap(find.text('الوجه مطابق للهوية'));
    await t.pump(const Duration(seconds: 1));
    expect(c.confirmed, [true]);
    expect(find.text('افحص'), findsOneWidget);
  });

  testWidgets('a failed confirmation does not open the gate', (t) async {
    final c = _FakeController()..fail = true;
    await _open(t, StudentFoundScreen(controller: c, student: _student));
    await t.tap(find.text('الوجه مطابق للهوية'));
    await t.pump(const Duration(seconds: 1));
    expect(find.text('افحص'), findsNothing);
    await t.pump(const Duration(seconds: 6));
  });

  testWidgets('a recently changed phone is announced', (t) async {
    await _open(t, StudentFoundScreen(controller: _FakeController(), student: const {..._student, 'new_phone': true}));
    expect(find.textContaining('جوال جديد'), findsOneWidget);
  });

  testWidgets('no device needs the name, the ID card and the phone put away', (t) async {
    final c = _FakeController();
    await _open(t, NoDeviceScreen(controller: c));
    await t.enterText(find.byType(TextField), '2022118');
    await t.tap(find.text('ابحث'));
    await t.pump(const Duration(seconds: 1));
    expect(find.text('سارة الطالبة'), findsOneWidget);

    bool checked(int i) => t.widget<Checkbox>(find.byType(Checkbox).at(i)).value ?? false;
    await t.tap(find.text('طابقت وجهه واسمه مع هويته'));
    await t.pump(const Duration(seconds: 1));
    expect(checked(0), isTrue);
    await t.tap(find.text('تسجيل'));
    await t.pump(const Duration(seconds: 1));
    expect(c.noDevice, isEmpty);

    // Another number drops both the name and the confirmation.
    await t.enterText(find.byType(TextField), '2022119');
    await t.pump(const Duration(milliseconds: 300));
    expect(find.text('سارة الطالبة'), findsNothing);
  });

  testWidgets('no device is recorded once everything is confirmed', (t) async {
    final c = _FakeController();
    await _open(t, NoDeviceScreen(controller: c));
    await t.enterText(find.byType(TextField), '2022118');
    await t.tap(find.text('ابحث'));
    await t.pump(const Duration(seconds: 1));
    await t.tap(find.byType(Checkbox).at(0));
    await t.pump(const Duration(seconds: 1));
    await t.tap(find.byType(Checkbox).at(1));
    await t.pump(const Duration(seconds: 1));
    await t.tap(find.text('تسجيل'));
    await t.pump(const Duration(seconds: 1));
    expect(c.noDevice, ['2022118']);
    await t.pump(const Duration(seconds: 6));
  });
}
