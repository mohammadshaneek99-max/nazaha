import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:nazaha/core/ble.dart';
import 'package:nazaha/core/proctor_controller.dart';
import 'package:nazaha/ui/proctor/hall_scan_screen.dart';
import 'package:nazaha/ui/proctor/live_view.dart';
import 'package:nazaha/ui/proctor/no_device_screen.dart';
import 'package:nazaha/ui/proctor/scan_screen.dart';
import 'package:nazaha/ui/widgets.dart';

class _FakeController extends ProctorController {
  _FakeController() : super('s1');
  final noDevice = <String>[];
  @override
  Future<Map<String, dynamic>> findStudent(String number) async =>
      {'full_name': 'سارة الطالبة', 'university_number': number, 'faculty': 'الهندسة'};

  @override
  Future<void> markNoDevice(String number, String reason) async => noDevice.add(number);
}

const _student = {
  'account_id': 'a1', 'full_name': 'محمد الطالب', 'university_number': '2021453',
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
  test('one phone in front of the camera is checked in once', () {
    var now = DateTime(2026, 12, 22, 10);
    final g = ScanGate(clock: () => now);
    expect(g.enter('NZ1.phone-a.100.aaaa'), isTrue);
    expect(g.enter('NZ1.phone-b.100.bbbb'), isFalse, reason: 'the first check-in is still running');
    g.leave(done: true);
    expect(g.enter('NZ1.phone-a.101.cccc'), isFalse, reason: 'same phone, new code');
    expect(g.enter('NZ1.phone-b.101.bbbb'), isTrue);
    g.leave(done: false);
    expect(g.enter('NZ1.phone-b.101.bbbb'), isFalse, reason: 'the reason stays on screen for a moment');
    now = now.add(const Duration(seconds: 4));
    expect(g.enter('NZ1.phone-b.102.dddd'), isTrue, reason: 'a failed check-in can be retried');
    g.leave(done: true);
    now = now.add(const Duration(seconds: 20));
    expect(g.enter('NZ1.phone-a.110.eeee'), isTrue);
  });

  testWidgets('a scanned student needs no tap', (t) async {
    await _open(t, ScanLayout(controller: _FakeController(), camera: const ColoredBox(color: Colors.black), last: _student));
    expect(find.text('محمد الطالب'), findsOneWidget);
    expect(find.textContaining('جوال جديد'), findsNothing);
    expect(find.byType(PrimaryButton), findsNothing);
  });

  testWidgets('a failed scan replaces the previous green mark', (t) async {
    await _open(t, ScanLayout(
      controller: _FakeController(), camera: const ColoredBox(color: Colors.black), last: _student, error: 'خطأ',
    ));
    expect(find.text('ما انمسح'), findsOneWidget);
    expect(find.text('محمد الطالب'), findsNothing);
  });

  testWidgets('a recently changed phone is announced', (t) async {
    await _open(t, ScanLayout(
      controller: _FakeController(), camera: const ColoredBox(color: Colors.black), last: const {..._student, 'new_phone': true},
    ));
    expect(find.textContaining('جوال جديد'), findsOneWidget);
  });

  testWidgets('the live list does not move under a finger', (t) async {
    HallStudent st(String id, String name, String status) =>
        HallStudent.fromJson({'account_id': id, 'full_name': name, 'status': status});
    final first = st('a1', 'محمد الطالب', 'asleep');
    final c = _FakeController()..students = [first, st('a2', 'سارة الطالبة', 'asleep')];
    await _open(t, Scaffold(body: LiveView(controller: c)));

    final finger = await t.startGesture(t.getCenter(find.text('محمد الطالب')));
    c.students = [st('a2', 'سارة الطالبة', 'screen_opened'), first];
    await t.pump(const Duration(seconds: 1));
    await finger.up();
    await t.pump();
    await t.pump(const Duration(seconds: 1));
    expect(find.text('محمد الطالب'), findsNWidgets(2), reason: 'the sheet is about the student who was touched');
    await t.pumpWidget(const SizedBox());
  });

  test('the detector never names its method', () {
    for (final h in ScanHealth.values) {
      expect(ScanHealthNotice.message(h) ?? '', isNot(contains('بلوتوث')), reason: h.name);
    }
  });

  testWidgets('no device shows the name first, then records it', (t) async {
    final c = _FakeController();
    await _open(t, NoDeviceScreen(controller: c));
    expect(find.text('تسجيل'), findsNothing);
    await t.enterText(find.byType(TextField), '2022118');
    await t.tap(find.text('ابحث'));
    await t.pump(const Duration(seconds: 1));
    expect(find.text('سارة الطالبة'), findsOneWidget);

    // Another number drops the name.
    await t.enterText(find.byType(TextField), '2022119');
    await t.pump(const Duration(milliseconds: 300));
    expect(find.text('سارة الطالبة'), findsNothing);

    await t.tap(find.text('ابحث'));
    await t.pump(const Duration(seconds: 1));
    await t.tap(find.text('تسجيل'));
    await t.pump(const Duration(seconds: 1));
    expect(c.noDevice, ['2022119']);
    await t.pump(const Duration(seconds: 6));
  });
}
