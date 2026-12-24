import 'dart:async';
import 'dart:io';

import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:nazaha/core/ble.dart';
import 'package:nazaha/core/lock_bridge.dart';
import 'package:nazaha/core/session_store.dart';
import 'package:nazaha/core/student_controller.dart';
import 'package:nazaha/ui/shared/visibility_screen.dart';
import 'package:nazaha/ui/student/locked_screen.dart';
import 'package:nazaha/ui/student/record_screen.dart';
import 'package:nazaha/ui/student/student_home.dart';
import 'package:nazaha/ui/student/student_permissions.dart';
import 'package:nazaha/ui/student/student_words.dart';
import 'package:nazaha/ui/theme.dart';
import 'package:permission_handler/permission_handler.dart';
import 'package:shared_preferences/shared_preferences.dart';

const _storage = MethodChannel('plugins.it_nomads.com/flutter_secure_storage');
const _permissions = MethodChannel('flutter.baseflutter.com/permissions/methods');

SessionData _student() => SessionData(
      token: 'x' * 64,
      deviceId: '00000000-0000-4000-8000-000000000001',
      qrSecret: 'ab' * 32,
      account: Account(id: '1', role: 'student', fullName: 'محمد الطالب', number: '2021453', institutionCode: 'demo', institutionName: 'جامعة تجريبية'),
    );

StudentController _exam({String status = 'running', String state = 'checked_in', bool enforced = true, bool locked = true}) {
  final ends = DateTime.now().add(const Duration(minutes: 84, seconds: 37));
  return StudentController(onSignedOut: () {})
    ..session = StudentSession.fromJson({
      'id': 's1', 'status': status, 'course_name': 'مختبر فحص المواد', 'hall_name': 'قاعة 104',
      'ends_at': status == 'running' ? ends.toUtc().toIso8601String() : null, 'ble_code': 1, 'duration_min': 120,
    }, {'seat': 'B12', 'ble_id': 3, 'state': state})
    ..native = NativeLockState(locked: locked, enforced: enforced, endsAt: ends, title: 'مختبر فحص المواد')
    ..phase = locked ? StudentPhase.locked : StudentPhase.ended;
}

final _violationAt = DateTime.utc(2026, 12, 20, 8, 42);

List<Map<String, dynamic>> _record({String status = 'ended', bool canAppeal = true, String? note = 'فتح جواله والمراقب بجانبه'}) => [
      {
        'session_id': 's3', 'course_name': 'فيزياء 101', 'hall_name': 'قاعة 104', 'started_at': '2026-12-20T08:00:00Z',
        'status': status, 'violation': true, 'excused': false, 'can_appeal': canAppeal, 'appeal': null,
        'recorded': {'reason': 'screen_opened', 'at': _violationAt.toIso8601String(), 'decided_at': '2026-12-20T08:44:00Z', 'note': note},
      },
      {
        'session_id': 's2', 'course_name': 'رياضيات هندسية', 'hall_name': 'قاعة 210', 'started_at': '2026-12-14T10:00:00Z',
        'status': 'ended', 'violation': false, 'excused': false, 'can_appeal': false, 'appeal': null, 'recorded': null,
      },
    ];

/// Every string on screen, to check what a student is never shown.
String _allText(WidgetTester t) => t.widgetList<Text>(find.byType(Text)).map((w) => w.data ?? w.textSpan?.toPlainText() ?? '').join('\n');

void main() {
  setUpAll(() async {
    TestWidgetsFlutterBinding.ensureInitialized();
    SharedPreferences.setMockInitialValues({});
    // The default test font is far wider and taller than the real one.
    final font = FontLoader('Plex');
    for (final w in ['Regular', 'Medium', 'SemiBold', 'Bold']) {
      final bytes = File('assets/fonts/IBMPlexSansArabic-$w.ttf').readAsBytesSync();
      font.addFont(Future.value(ByteData.view(bytes.buffer)));
    }
    await font.load();
    // The Bluetooth plugin has no implementation under test and fails once, in the background, when first touched.
    runZonedGuarded(() => BleService.instance.radioOff, (_, __) {});
  });

  setUp(() {
    SessionStore.instance.current = _student();
    final m = TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger;
    // The first-run explanation has been seen, and every permission is granted.
    m.setMockMethodCallHandler(_storage, (call) async => call.method == 'read' ? '1' : null);
    m.setMockMethodCallHandler(_permissions, (call) async => PermissionStatus.granted.index);
  });

  tearDown(() {
    final m = TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger;
    m.setMockMethodCallHandler(_storage, null);
    m.setMockMethodCallHandler(_permissions, null);
  });

  /// A layout that does not fit throws, so opening a screen is also the check that nothing is cut off.
  Future<void> open(WidgetTester t, Widget screen, {Size size = const Size(390, 844), double textScale = 1}) async {
    t.view.physicalSize = size * 3;
    t.view.devicePixelRatio = 3;
    t.platformDispatcher.textScaleFactorTestValue = textScale;
    addTearDown(t.platformDispatcher.clearTextScaleFactorTestValue);
    addTearDown(t.view.reset);
    // Real time, so the controller's first request and the permission check can finish.
    await t.runAsync(() async {
      await t.pumpWidget(MaterialApp(
        theme: Nz.theme(),
        home: Directionality(textDirection: TextDirection.rtl, child: screen),
      ));
      await Future<void>.delayed(const Duration(milliseconds: 200));
    });
    await t.pump(const Duration(seconds: 1));
  }

  Future<void> close(WidgetTester t) => t.pumpWidget(const SizedBox());

  group('words', () {
    test('minutes take the noun form their number needs', () {
      expect(minutesLabel(0), 'أقل من دقيقة');
      expect(minutesLabel(1), 'دقيقة واحدة');
      expect(minutesLabel(2), 'دقيقتان');
      expect(minutesLabel(3), '3 دقائق');
      expect(minutesLabel(10), '10 دقائق');
      expect(minutesLabel(11), '11 دقيقة');
      expect(minutesLabel(84), '84 دقيقة');
      expect(minutesLabel(105), '105 دقائق');
      expect(minutesLabel(120), '120 دقيقة');
    });

    test('clock time is twelve-hour with the Arabic half-day mark', () {
      expect(clockTime(DateTime(2026, 12, 27, 0, 5)), '12:05 ص');
      expect(clockTime(DateTime(2026, 12, 27, 9, 30)), '9:30 ص');
      expect(clockTime(DateTime(2026, 12, 27, 12)), '12:00 م');
      expect(clockTime(DateTime(2026, 12, 27, 13, 48)), '1:48 م');
    });

    test('every alert a proctor can decide on has its own plain reason', () {
      const alerts = [
        'screen_opened', 'exit_attempt', 'not_locked', 'unlocked_boot', 'unexpected_shutdown', 'offline',
        'device_detected', 'unseen', 'phone_moved', 'camera_opened', 'screen_lit', 'call_connected', 'monitor_gap', 'app_covered',
      ];
      final reasons = {for (final a in alerts) recordedReason(a)};
      expect(reasons.length, alerts.length);
      expect(reasons, isNot(contains(recordedReason(null))));
    });

    test('a violation with no alert behind it is put down to the proctor, never shown as a raw code', () {
      for (final status in [null, 'locked', 'asleep', 'ready', 'something_new']) {
        expect(recordedReason(status), contains('المراقب'), reason: '$status');
      }
    });
  });

  group('released early', () {
    test('only a student let go while the exam still runs counts as released', () {
      expect(_exam(state: 'finished').session!.released, isTrue);
      expect(_exam().session!.released, isFalse);
      expect(_exam(status: 'ended', state: 'finished').session!.released, isFalse);
    });

    testWidgets('the exam screen says to be released before opening the phone', (t) async {
      await open(t, LockedScreen(controller: _exam()));
      expect(find.textContaining('اطلب من المراقب إخراجك من الامتحان'), findsOneWidget);
      await close(t);
    });

    testWidgets('it says so while waiting for the start too, when it is actually read', (t) async {
      await open(t, LockedScreen(controller: _exam(status: 'preparing')));
      expect(find.text('بانتظار البدء'), findsOneWidget);
      expect(find.textContaining('اطلب من المراقب إخراجك من الامتحان'), findsOneWidget);
      await close(t);
    });

    testWidgets('home tells a released student that the proctor let him go', (t) async {
      await open(t, StudentHome(controller: _exam(state: 'finished', locked: false)));
      expect(find.textContaining('أخرجك المراقب من الامتحان'), findsOneWidget);
      await close(t);
    });

    testWidgets('an exam that simply ended is not described as a release', (t) async {
      await open(t, StudentHome(controller: _exam(status: 'ended', locked: false)));
      expect(find.textContaining('انتهى الامتحان'), findsOneWidget);
      expect(find.textContaining('أخرجك المراقب'), findsNothing);
      await close(t);
    });
  });

  group('before the exam', () {
    testWidgets('a low battery is named with what to do', (t) async {
      final c = StudentController(onSignedOut: () {})..battery = 12;
      await open(t, StudentHome(controller: c));
      expect(find.textContaining('بطاريتك 12%'), findsOneWidget);
      await close(t);
    });

    testWidgets('no internet says the code works and what is still needed', (t) async {
      final c = StudentController(onSignedOut: () {})..online = false;
      await open(t, StudentHome(controller: c));
      expect(find.textContaining('شغّل الإنترنت قبل بدء الامتحان'), findsOneWidget);
      expect(find.textContaining('عادي'), findsNothing);
      await close(t);
    });

    test('refused permissions are read from the system, granted ones are not listed', () async {
      final m = TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger;
      expect(await StudentPermission.missing(), isEmpty);
      m.setMockMethodCallHandler(_permissions, (call) async => PermissionStatus.denied.index);
      expect(await StudentPermission.missing(), [StudentPermission.bluetooth, StudentPermission.notifications]);
      m.setMockMethodCallHandler(
          _permissions, (call) async => (call.arguments == Permission.notification.value ? PermissionStatus.granted : PermissionStatus.denied).index);
      expect(await StudentPermission.missing(), [StudentPermission.bluetooth]);
    });

    testWidgets('a refused permission is named, one notice each', (t) async {
      TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger
          .setMockMethodCallHandler(_permissions, (call) async => PermissionStatus.denied.index);
      await open(t, StudentHome(controller: StudentController(onSignedOut: () {})));
      expect(find.text('نزاهة غير مسموح له بالبلوتوث'), findsOneWidget);
      expect(find.text('إشعارات نزاهة مقفلة'), findsOneWidget);
      await close(t);
    });

    testWidgets('with everything granted there is no notice', (t) async {
      await open(t, StudentHome(controller: StudentController(onSignedOut: () {})));
      expect(find.textContaining('اضغط هنا لفتح الإعدادات'), findsNothing);
      await close(t);
    });

    testWidgets('the first-run page says the phone is about to ask, and why', (t) async {
      await open(t, const VisibilityScreen(firstRun: true));
      await t.scrollUntilVisible(find.text('متابعة'), 200);
      expect(find.textContaining('يسألك جوالك عن الإشعارات والبلوتوث'), findsOneWidget);
      await close(t);
    });

    testWidgets('opened later from the menu it asks for nothing', (t) async {
      await open(t, const VisibilityScreen());
      expect(find.textContaining('يسألك جوالك'), findsNothing);
      expect(find.text('متابعة'), findsNothing);
      await close(t);
    });
  });

  group('record', () {
    testWidgets('a violation shows what was recorded, when, and the note, above the appeal button', (t) async {
      await open(t, RecordScreen(load: () async => _record()));
      final reason = find.text(recordedReason('screen_opened'));
      expect(reason, findsOneWidget);
      expect(find.text('الساعة ${clockTime(_violationAt.toLocal())}'), findsOneWidget);
      expect(find.text('ملاحظة المراقب: فتح جواله والمراقب بجانبه'), findsOneWidget);
      expect(t.getTopLeft(reason).dy, lessThan(t.getTopLeft(find.text('اعتراض على المخالفة')).dy));
      await close(t);
    });

    testWidgets('the appeal form repeats what was recorded before the text field', (t) async {
      await open(t, RecordScreen(load: () async => _record()));
      await t.tap(find.text('اعتراض على المخالفة'));
      await t.pump(const Duration(seconds: 1));
      final inDialog = find.descendant(of: find.byType(AlertDialog), matching: find.text(recordedReason('screen_opened')));
      expect(inDialog, findsOneWidget);
      expect(t.getTopLeft(inDialog).dy, lessThan(t.getTopLeft(find.byType(TextField)).dy));
      await close(t);
    });

    testWidgets('no note from the proctor leaves no empty line', (t) async {
      await open(t, RecordScreen(load: () async => _record(note: null)));
      expect(find.textContaining('ملاحظة المراقب'), findsNothing);
      await close(t);
    });

    testWidgets('during the exam the student is told when he can object', (t) async {
      await open(t, RecordScreen(load: () async => _record(status: 'running', canAppeal: false)));
      expect(find.text('يمكنك الاعتراض بعد انتهاء الامتحان.'), findsOneWidget);
      expect(find.text('اعتراض على المخالفة'), findsNothing);
      await close(t);
    });

    testWidgets('an exam without a violation shows nothing recorded', (t) async {
      await open(t, RecordScreen(load: () async => [_record().last]));
      expect(find.text('ما سُجّل عليك'), findsNothing);
      expect(find.text('بدون مخالفة'), findsOneWidget);
      await close(t);
    });
  });

  group('every student screen', () {
    final screens = <String, Widget Function()>{
      'home': () => StudentHome(controller: StudentController(onSignedOut: () {})..battery = 9),
      'home, released': () => StudentHome(controller: _exam(state: 'finished', locked: false)),
      'exam': () => LockedScreen(controller: _exam()),
      'exam, waiting': () => LockedScreen(controller: _exam(status: 'preparing')),
      'exam, left the app': () => LockedScreen(controller: _exam(enforced: false)),
      'record': () => RecordScreen(load: () async => _record()),
      'first run': () => const VisibilityScreen(firstRun: true),
    };

    for (final e in screens.entries) {
      testWidgets('${e.key}: fits at text size 1.3, on a 390 and a 320 point screen', (t) async {
        await open(t, e.value(), textScale: 1.3);
        await close(t);
        await open(t, e.value(), size: const Size(320, 568), textScale: 1.3);
        await close(t);
      });

      // A Microsoft university's student has neither, so neither may be mentioned to him.
      testWidgets('${e.key}: no password or activation-code wording', (t) async {
        await open(t, e.value());
        expect(_allText(t), isNot(matches(RegExp('كلمة المرور|كلمة السر|رمز التفعيل|كود التفعيل|فعّل حسابك'))));
        await close(t);
      });
    }
  });

  group('screen reader', () {
    testWidgets('the code, its renewal and the manual code have Arabic labels', (t) async {
      final handle = t.ensureSemantics();
      await open(t, StudentHome(controller: StudentController(onSignedOut: () {})));
      expect(find.bySemanticsLabel(RegExp('رمز الدخول')), findsOneWidget);
      await t.tap(find.textContaining('أظهر الرمز اليدوي'));
      await t.pump(const Duration(seconds: 1));
      // Six digits read one by one.
      final spoken = RegExp(r'^\d( \d){5}$');
      expect(find.byWidgetPredicate((w) => w is Semantics && spoken.hasMatch(w.properties.label ?? '')), findsOneWidget);
      await close(t);
      handle.dispose();
    });

    testWidgets('the countdown is read as whole minutes, not as changing digits', (t) async {
      final handle = t.ensureSemantics();
      await open(t, LockedScreen(controller: _exam()));
      expect(find.bySemanticsLabel(RegExp('الوقت المتبقي 8[34] دقيقة')), findsOneWidget);
      await close(t);
      handle.dispose();
    });
  });
}
