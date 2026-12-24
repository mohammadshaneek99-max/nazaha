import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:nazaha/core/ble.dart';
import 'package:nazaha/core/proctor_controller.dart';
import 'package:nazaha/ui/proctor/hall_scan_screen.dart';
import 'package:nazaha/ui/proctor/live_view.dart';
import 'package:nazaha/ui/proctor/no_device_screen.dart';
import 'package:nazaha/ui/proctor/proctor_notices.dart';
import 'package:nazaha/ui/proctor/scan_screen.dart';
import 'package:nazaha/ui/widgets.dart';

class _FakeController extends ProctorController {
  _FakeController() : super('s1');
  final noDevice = <String>[];
  final decisions = <(String, String, String?)>[];
  String? state;
  @override
  Future<Map<String, dynamic>> findStudent(String number) async =>
      {'full_name': 'سارة الطالبة', 'university_number': number, 'faculty': 'الهندسة', 'state': state};

  @override
  Future<void> decide(String accountId, String decision, {String? note}) async => decisions.add((accountId, decision, note));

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
    // No reason is chosen for him: the record says what the proctor picked.
    await t.tap(find.text('تسجيل'));
    await t.pump(const Duration(seconds: 1));
    expect(c.noDevice, isEmpty);
    await t.tap(find.text('ما معه جوال'));
    await t.pump();
    await t.tap(find.text('تسجيل'));
    await t.pump(const Duration(seconds: 1));
    expect(c.noDevice, ['2022119']);
    await t.pump(const Duration(seconds: 6));
  });

  testWidgets('turning a scanned student into "no phone" asks first', (t) async {
    final c = _FakeController()..state = 'checked_in';
    await _open(t, NoDeviceScreen(controller: c));
    await t.enterText(find.byType(TextField), '2022118');
    await t.tap(find.text('ابحث'));
    await t.pump(const Duration(seconds: 1));
    expect(find.textContaining('ممسوح بجواله'), findsOneWidget);
    await t.tap(find.text('جواله معطّل'));
    await t.pump();
    await t.tap(find.text('تسجيل'));
    await t.pump(const Duration(seconds: 1));
    expect(c.noDevice, isEmpty, reason: 'nothing is saved before the proctor confirms');
    await t.tap(find.text('حوّله لبدون جوال'));
    await t.pump(const Duration(seconds: 1));
    expect(c.noDevice, ['2022118']);
    await t.pump(const Duration(seconds: 6));
  });

  testWidgets('security test mode is stated on the scan screen', (t) async {
    final c = _FakeController();
    await _open(t, ScanLayout(controller: c, camera: const ColoredBox(color: Colors.black)));
    expect(find.text(SecurityTestStrip.text), findsNothing);
    c.securityTest = true;
    await _open(t, ScanLayout(controller: c, camera: const ColoredBox(color: Colors.black)));
    expect(find.text(SecurityTestStrip.text), findsOneWidget);
  });

  test('an answer is held back only when it no longer fits the student', () {
    expect(LiveView.outdated('excuse', 'screen_opened', 'screen_opened'), isFalse);
    expect(LiveView.outdated('excuse', 'screen_opened', 'asleep'), isTrue, reason: 'a colleague decided meanwhile');
    expect(LiveView.outdated('violation', 'screen_opened', 'asleep'), isTrue);
    expect(LiveView.outdated('violation', 'asleep', 'locked'), isFalse, reason: 'seen by eye; the screen state does not matter');
    expect(LiveView.outdated('release', 'screen_opened', 'asleep'), isFalse);
  });

  test('how long an alert has waited is said in a few words', () {
    expect(LiveView.since(const Duration(seconds: 40)), 'من أقل من دقيقة');
    expect(LiveView.since(const Duration(seconds: -3)), 'من أقل من دقيقة', reason: 'clocks differ by seconds');
    expect(LiveView.since(const Duration(minutes: 7, seconds: 30)), 'من 7 دقيقة');
    expect(LiveView.since(const Duration(hours: 2)), 'من أكثر من ساعة');
  });

  test('a row reads as one sentence', () {
    final s = HallStudent.fromJson({'account_id': 'a1', 'full_name': 'محمد الطالب', 'seat': 'B7', 'status': 'screen_opened'});
    expect(LiveView.rowLabel(s), 'محمد الطالب، المقعد B7، فتح جواله');
  });

  testWidgets('a violation goes out with what the proctor saw', (t) async {
    final c = _FakeController()
      ..students = [HallStudent.fromJson({'account_id': 'a1', 'full_name': 'محمد الطالب', 'status': 'asleep'})];
    await _open(t, Scaffold(body: LiveView(controller: c)));
    await t.tap(find.text('محمد الطالب'));
    await t.pump(const Duration(seconds: 1));
    await t.ensureVisible(find.text('تسجيل مخالفة'));
    await t.pump(const Duration(milliseconds: 300));
    await t.tap(find.text('تسجيل مخالفة'));
    await t.pump(const Duration(seconds: 1));
    await t.tap(find.text('ورقة أو كتابة'));
    await t.pump();
    await t.tap(find.text('تسجيل'));
    await t.pump(const Duration(seconds: 1));
    expect(c.decisions, [('a1', 'violation', 'ورقة أو كتابة')]);
    await t.pumpWidget(const SizedBox());
  });

  testWidgets('a hall release needs a reason', (t) async {
    String? reason = 'unset';
    await _open(t, Scaffold(
      body: Builder(
        builder: (context) => TextButton(
          onPressed: () async => reason =
              await askReason(context, title: 'طوارئ', body: 'نص', choices: const ['إنذار حريق'], ok: 'فكّ الجوالات', required: true),
          child: const Text('open'),
        ),
      ),
    ));
    await t.tap(find.text('open'));
    await t.pump(const Duration(seconds: 1));
    await t.tap(find.text('فكّ الجوالات'));
    await t.pump(const Duration(seconds: 1));
    expect(reason, 'unset', reason: 'the button does nothing without a reason');
    await t.tap(find.text('إنذار حريق'));
    await t.pump();
    await t.tap(find.text('فكّ الجوالات'));
    await t.pump(const Duration(seconds: 1));
    expect(reason, 'إنذار حريق');
  });
}
