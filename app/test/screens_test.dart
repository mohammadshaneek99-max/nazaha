// Golden screenshots, generated in CI and pushed to the `screenshots` branch.
import 'dart:async';
import 'dart:io';

import 'package:flutter/foundation.dart';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_localizations/flutter_localizations.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:intl/date_symbol_data_local.dart';
import 'package:nazaha/config.dart';
import 'package:nazaha/core/ble.dart';
import 'package:nazaha/core/device_radar.dart';
import 'package:nazaha/core/lock_bridge.dart';
import 'package:nazaha/core/proctor_controller.dart';
import 'package:nazaha/core/session_store.dart';
import 'package:nazaha/core/student_controller.dart';
import 'package:nazaha/ui/auth/login_screen.dart';
import 'package:nazaha/ui/proctor/hall_scan_screen.dart';
import 'package:nazaha/ui/proctor/live_view.dart';
import 'package:nazaha/ui/proctor/no_device_screen.dart';
import 'package:nazaha/ui/proctor/proctor_home.dart';
import 'package:nazaha/ui/proctor/scan_screen.dart';
import 'package:nazaha/ui/proctor/session_stages.dart';
import 'package:nazaha/ui/shared/visibility_screen.dart';
import 'package:nazaha/ui/student/locked_screen.dart';
import 'package:nazaha/ui/student/record_screen.dart';
import 'package:nazaha/ui/student/student_home.dart';
import 'package:nazaha/ui/theme.dart';
import 'package:permission_handler/permission_handler.dart';
import 'package:shared_preferences/shared_preferences.dart';

Future<void> _loadFont(String family, List<String> files) async {
  final loader = FontLoader(family);
  for (final f in files) {
    final bytes = File(f).readAsBytesSync();
    loader.addFont(Future.value(ByteData.view(bytes.buffer)));
  }
  await loader.load();
}

Widget _app(Widget home) => MaterialApp(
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

SessionData _session(String role) => SessionData(
      token: 'x' * 64,
      deviceId: '00000000-0000-4000-8000-000000000001',
      qrSecret: 'ab' * 32,
      account: Account(
        id: '1',
        role: role,
        fullName: role == 'student' ? 'محمد الطالب' : 'د. أحمد المراقب',
        number: role == 'student' ? '2021453' : null,
        institutionCode: 'demo',
        institutionName: 'جامعة تجريبية',
      ),
    );

/// [act] runs on the open screen before the picture is taken, for a state that needs a tap to reach.
Future<void> _shot(WidgetTester tester, Widget home, String name,
    {Size size = const Size(1179, 2556), double textScale = 1, Future<void> Function()? act}) async {
  tester.view.physicalSize = size;
  tester.view.devicePixelRatio = 3;
  tester.platformDispatcher.textScaleFactorTestValue = textScale;
  addTearDown(tester.platformDispatcher.clearTextScaleFactorTestValue);
  await tester.runAsync(() async {
    await tester.pumpWidget(_app(home));
    for (final e in find.byType(Image).evaluate()) {
      await precacheImage((e.widget as Image).image, e);
    }
    await Future<void>.delayed(const Duration(milliseconds: 200));
  });
  await tester.pump(const Duration(milliseconds: 900));
  if (act != null) {
    await act();
    // One frame to start a dialog's entrance, one to finish it.
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 900));
  }
  await expectLater(find.byType(MaterialApp), matchesGoldenFile('../screenshots/$name.png'));
  await tester.pumpWidget(const SizedBox());
}

class _FoundStudent extends ProctorController {
  _FoundStudent() : super('s1');
  @override
  Future<Map<String, dynamic>> findStudent(String number) async =>
      {'full_name': 'سارة الطالبة', 'university_number': number, 'faculty': 'كلية الهندسة'};
}

void main() {
  setUpAll(() async {
    TestWidgetsFlutterBinding.ensureInitialized();
    SharedPreferences.setMockInitialValues({});
    final m = TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger;
    for (final ch in ['plugins.it_nomads.com/flutter_secure_storage', 'dev.fluttercommunity.plus/battery', 'dev.fluttercommunity.plus/device_info']) {
      m.setMockMethodCallHandler(MethodChannel(ch), (call) async => null);
    }
    await initializeDateFormatting('ar');
    await _loadFont('Plex', [
      'assets/fonts/IBMPlexSansArabic-Regular.ttf',
      'assets/fonts/IBMPlexSansArabic-Medium.ttf',
      'assets/fonts/IBMPlexSansArabic-SemiBold.ttf',
      'assets/fonts/IBMPlexSansArabic-Bold.ttf',
    ]);
    final root = Platform.environment['FLUTTER_ROOT'] ?? '';
    await _loadFont('MaterialIcons', ['$root/bin/cache/artifacts/material_fonts/MaterialIcons-Regular.otf']);
  });

  testWidgets('login', (t) async {
    AppConfig.microsoftEnabled = true;
    addTearDown(() => AppConfig.microsoftEnabled = false);
    await _shot(t, const LoginScreen(), '1_login');
  });

  testWidgets('login by address', (t) async {
    addTearDown(t.view.reset);
    await _shot(t, const LoginScreen(), '1b_login_address');
    t.view.viewInsets = const FakeViewPadding(bottom: 1010);
    await _shot(t, const LoginScreen(), '1c_login_keyboard');
  });

  testWidgets('student', (t) async {
    SessionStore.instance.current = _session('student');
    await _shot(t, const StudentHome(), '2_student');
  });

  testWidgets('proctor', (t) async {
    SessionStore.instance.current = _session('proctor');
    await _shot(t, const ProctorHome(), '3_proctor');
  });

  testWidgets('locked', (t) async {
    SessionStore.instance.current = _session('student');
    final ends = DateTime.now().add(const Duration(minutes: 84, seconds: 37));
    final c = StudentController(onSignedOut: () {})
      ..session = StudentSession.fromJson({
        'id': 's1', 'status': 'running', 'course_name': 'مختبر فحص المواد', 'hall_name': 'قاعة 104',
        'ends_at': ends.toUtc().toIso8601String(), 'ble_code': 1, 'duration_min': 120,
      }, {'seat': 'B12', 'ble_id': 3, 'state': 'checked_in', 'status': 'locked'})
      ..native = NativeLockState(locked: true, endsAt: ends, title: 'مختبر فحص المواد')
      ..phase = StudentPhase.locked;
    await _shot(t, LockedScreen(controller: c), '4_locked');
    await _shot(t, LockedScreen(controller: c), '4b_locked_small', size: const Size(960, 1704));
  });

  // Lock requested but not enforced (e.g. Guided Access off).
  testWidgets('locked not enforced', (t) async {
    SessionStore.instance.current = _session('student');
    final ends = DateTime.now().add(const Duration(minutes: 84, seconds: 37));
    final c = StudentController(onSignedOut: () {})
      ..session = StudentSession.fromJson({
        'id': 's1', 'status': 'running', 'course_name': 'مختبر فحص المواد', 'hall_name': 'قاعة 104',
        'ends_at': ends.toUtc().toIso8601String(), 'ble_code': 1, 'duration_min': 120,
      }, {'seat': 'B12', 'ble_id': 3, 'state': 'checked_in', 'status': 'not_locked'})
      ..native = NativeLockState(locked: true, enforced: false, endsAt: ends, title: 'مختبر فحص المواد')
      ..phase = StudentPhase.locked;
    await _shot(t, LockedScreen(controller: c), '5_locked_not_enforced');
  });

  // Live roster: one locked, one unseen, one exit attempt.
  testWidgets('proctor live', (t) async {
    SessionStore.instance.current = _session('proctor');
    final ends = DateTime.now().add(const Duration(minutes: 84));
    Map<String, dynamic> st(String id, String name, String num, String seat, String status, int bat) => {
          'account_id': id, 'full_name': name, 'university_number': num, 'seat': seat,
          'ble_id': int.parse(id), 'status': status, 'battery': bat, 'violation': false,
        };
    final c = ProctorController('s1')
      ..session = HallSession.fromJson({
        'id': 's1', 'status': 'running', 'course_name': 'مختبر فحص المواد', 'hall_name': 'قاعة 104',
        'duration_min': 120, 'ends_at': ends.toUtc().toIso8601String(), 'join_code': '468662', 'ble_code': 14925,
      })
      ..students = [
        HallStudent.fromJson(st('2', 'سارة الطالبة', '2022118', 'A2', 'screen_opened', 64)),
        HallStudent.fromJson(st('3', 'خالد يوسف', '2023104', 'B7', 'phone_moved', 88)),
        HallStudent.fromJson(st('4', 'ليان عمر', '2023119', 'B8', 'camera_opened', 71)),
        HallStudent.fromJson(st('1', 'محمد الطالب', '2021453', 'A1', 'asleep', 80)),
      ]
      ..redCount = 1;
    c.presence
      ..feed(2, -64)
      ..feed(1, -74);
    await _shot(t, Scaffold(body: LiveView(controller: c)), '6_proctor_live');
  });

  ProctorController hall(String status, List<Map<String, dynamic>> students) => ProctorController('s1')
    ..session = HallSession.fromJson({
      'id': 's1', 'status': status, 'course_name': 'مختبر فحص المواد', 'hall_name': 'قاعة 104',
      'duration_min': 120, 'join_code': '468662', 'ble_code': 14925,
    })
    ..students = [for (final s in students) HallStudent.fromJson(s)];

  testWidgets('what is seen', (t) async {
    await _shot(t, const VisibilityScreen(firstRun: true), '12_visibility');
  });

  testWidgets('roster before the start', (t) async {
    final c = hall('preparing', [
      {'account_id': '2', 'full_name': 'سارة الطالبة', 'university_number': '2022118', 'status': 'screen_opened'},
      {'account_id': '1', 'full_name': 'محمد الطالب', 'university_number': '2021453', 'status': 'ready'},
    ]);
    await _shot(t, RosterScreen(controller: c), '10_roster');
  });

  testWidgets('ended with undecided alerts', (t) async {
    final c = hall('ended', [
      {'account_id': '2', 'full_name': 'سارة الطالبة', 'status': 'finished', 'open_alert': 'screen_opened'},
      {'account_id': '3', 'full_name': 'خالد يوسف', 'status': 'violation', 'violation': true},
      {'account_id': '1', 'full_name': 'محمد الطالب', 'status': 'finished'},
    ]);
    await _shot(t, Scaffold(body: SafeArea(child: EndedView(controller: c))), '11_ended');
  });

  // Checked in and locked before the exam starts.
  testWidgets('locked waiting', (t) async {
    SessionStore.instance.current = _session('student');
    final ends = DateTime.now().add(const Duration(minutes: 180));
    final c = StudentController(onSignedOut: () {})
      ..session = StudentSession.fromJson({
        'id': 's1', 'status': 'preparing', 'course_name': 'مختبر فحص المواد', 'hall_name': 'قاعة 104',
        'ends_at': null, 'ble_code': 1, 'duration_min': 120,
      }, {'seat': 'B12', 'ble_id': 3, 'state': 'checked_in', 'status': 'ready'})
      ..native = NativeLockState(locked: true, endsAt: ends, title: 'مختبر فحص المواد')
      ..phase = StudentPhase.locked;
    await _shot(t, LockedScreen(controller: c), '7_locked_waiting');
  });

  // iOS without Guided Access runs in monitor mode and still shows the QR.
  testWidgets('student ios monitor mode', (t) async {
    SessionStore.instance.current = _session('student');
    final m = TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger;
    m.setMockMethodCallHandler(const MethodChannel('nazaha/lock'), (call) async => call.method == 'guidedAccess' ? false : null);
    debugDefaultTargetPlatformOverride = TargetPlatform.iOS;
    try {
      await _shot(t, const StudentHome(), '8_student_ios_monitor');
    } finally {
      debugDefaultTargetPlatformOverride = null;
      m.setMockMethodCallHandler(const MethodChannel('nazaha/lock'), null);
    }
  });

  // Device detector: earbuds very close, a phone nearby, one far device.
  DeviceRadar demoRadar() {
    var now = DateTime(2026, 12, 18, 10);
    final r = DeviceRadar(clock: () => now)..bindSession('demo-radar');
    final md = {
      'buds': Uint8List.fromList([0x4C, 0x00, 0x07, 0x19]),
      'phone': Uint8List.fromList([0x75, 0x00, 0x42]),
      'laptop': Uint8List.fromList([0x06, 0x00, 0x01]),
    };
    for (var i = 0; i < 3; i++) {
      r.feed(id: 'buds', name: '', rssi: -48, manufacturerData: md['buds']!);
      r.feed(id: 'phone', name: 'HONOR X8', rssi: -66, manufacturerData: md['phone']!);
      r.feed(id: 'laptop', name: '', rssi: -77, manufacturerData: md['laptop']!);
      now = now.add(const Duration(seconds: 1));
    }
    return r;
  }

  testWidgets('hall scan', (t) async {
    SessionStore.instance.current = _session('proctor');
    final c = ProctorController('demo-radar')
      ..students = [
        for (final (id, name, seat) in [(1, 'محمد الطالب', 'A1'), (2, 'سارة الطالبة', 'A2')])
          HallStudent.fromJson({'account_id': '$id', 'full_name': name, 'seat': seat, 'ble_id': id, 'status': 'locked'}),
      ];
    c.presence
      ..feed(2, -64)
      ..feed(1, -74);
    await _shot(t, HallScanScreen(controller: c, radar: demoRadar(), startScan: false), '9_hall_scan');
  });

  // The camera has no picture in tests; a plain dark surface stands in for it.
  testWidgets('scan', (t) async {
    SessionStore.instance.current = _session('proctor');
    HallStudent st(int id, String status, {bool locked = false}) =>
        HallStudent.fromJson({'account_id': '$id', 'full_name': 'x', 'ble_id': id, 'status': status, 'locked_now': locked});
    final c = ProctorController('s1')..students = [st(1, 'locked', locked: true), st(2, 'locked')];
    const camera = ColoredBox(color: Color(0xFF2A2F3A));
    await _shot(t, ScanLayout(controller: c, camera: camera), '11_scan_ready');
    await _shot(
      t,
      ScanLayout(controller: c, camera: camera, last: const {
        'account_id': '1', 'full_name': 'محمد الطالب', 'university_number': '2021453', 'faculty': 'كلية الهندسة',
      }),
      '12_scan_done',
    );
    await _shot(
      t,
      ScanLayout(controller: c, camera: camera, last: const {
        'account_id': '2', 'full_name': 'سارة الطالبة', 'university_number': '2022118', 'faculty': 'كلية الهندسة', 'new_phone': true,
      }),
      '13_scan_new_phone',
    );
    await _shot(t, ScanLayout(controller: c, camera: camera, error: 'الطالب مسجّل في جلسة أخرى: فيزياء 101'), '15_scan_failed');
  });

  testWidgets('no device, student found', (t) async {
    SessionStore.instance.current = _session('proctor');
    t.view.physicalSize = const Size(1179, 2556);
    t.view.devicePixelRatio = 3;
    await t.pumpWidget(_app(NoDeviceScreen(controller: _FoundStudent())));
    await t.enterText(find.byType(TextField), '2022118');
    await t.tap(find.text('ابحث'));
    await t.pump(const Duration(seconds: 1));
    await expectLater(find.byType(MaterialApp), matchesGoldenFile('../screenshots/14_no_device.png'));
    await t.pumpWidget(const SizedBox());
  });

  testWidgets('device finder', (t) async {
    SessionStore.instance.current = _session('proctor');
    await _shot(t, DeviceFinderScreen(radar: demoRadar(), deviceId: 'buds'), '10_device_finder');
  });

  // Let go by the proctor while the exam still runs for the others.
  testWidgets('student released early', (t) async {
    SessionStore.instance.current = _session('student');
    final c = StudentController(onSignedOut: () {})
      ..session = StudentSession.fromJson({
        'id': 's1', 'status': 'running', 'course_name': 'مختبر فحص المواد', 'hall_name': 'قاعة 104',
        'ends_at': DateTime.now().add(const Duration(minutes: 50)).toUtc().toIso8601String(), 'ble_code': 1, 'duration_min': 120,
      }, {'seat': 'B12', 'ble_id': 3, 'state': 'finished'})
      ..phase = StudentPhase.ended;
    await _shot(t, StudentHome(controller: c), '20_student_released');
  });

  // Past the first run, with a low battery and both permissions refused.
  testWidgets('student warnings before the exam', (t) async {
    SessionStore.instance.current = _session('student');
    final m = TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger;
    const storage = MethodChannel('plugins.it_nomads.com/flutter_secure_storage');
    const permissions = MethodChannel('flutter.baseflow.com/permissions/methods');
    m.setMockMethodCallHandler(storage, (call) async => call.method == 'read' ? '1' : null);
    m.setMockMethodCallHandler(permissions, (call) async => PermissionStatus.denied.index);
    // The Bluetooth plugin has no implementation under test and fails once, in the background, when first touched.
    runZonedGuarded(() => BleService.instance.radioOff, (_, __) {});
    try {
      await _shot(t, StudentHome(controller: StudentController(onSignedOut: () {})..battery = 12), '21_student_warnings');
      await _shot(t, StudentHome(controller: StudentController(onSignedOut: () {})..battery = 12), '21b_student_warnings_large_text',
          textScale: 1.3);
    } finally {
      m.setMockMethodCallHandler(storage, (call) async => null);
      m.setMockMethodCallHandler(permissions, null);
    }
  });

  testWidgets('locked, large text', (t) async {
    SessionStore.instance.current = _session('student');
    final ends = DateTime.now().add(const Duration(minutes: 84, seconds: 37));
    final c = StudentController(onSignedOut: () {})
      ..session = StudentSession.fromJson({
        'id': 's1', 'status': 'running', 'course_name': 'مختبر فحص المواد', 'hall_name': 'قاعة 104',
        'ends_at': ends.toUtc().toIso8601String(), 'ble_code': 1, 'duration_min': 120,
      }, {'seat': 'B12', 'ble_id': 3, 'state': 'checked_in', 'status': 'locked'})
      ..native = NativeLockState(locked: true, endsAt: ends, title: 'مختبر فحص المواد')
      ..phase = StudentPhase.locked;
    await _shot(t, LockedScreen(controller: c), '4c_locked_large_text', textScale: 1.3);
  });

  testWidgets('student record', (t) async {
    SessionStore.instance.current = _session('student');
    Map<String, dynamic> exam(String id, String course, String day,
            {bool violation = false, Map<String, dynamic>? appeal, Map<String, dynamic>? recorded}) =>
        {
          'session_id': id, 'course_name': course, 'hall_name': 'قاعة 104', 'started_at': '2026-12-${day}T08:00:00Z', 'status': 'ended',
          'violation': violation, 'excused': false, 'can_appeal': violation && appeal == null, 'appeal': appeal, 'recorded': recorded,
        };
    Future<List<Map<String, dynamic>>> load() async => [
          exam('s3', 'فيزياء 101', '20', violation: true, recorded: {
            'reason': 'screen_opened', 'at': '2026-12-20T08:42:00Z', 'decided_at': '2026-12-20T08:44:00Z', 'note': 'فتح جواله والمراقب بجانبه',
          }),
          exam('s2', 'رياضيات هندسية', '14', violation: true,
              appeal: {'status': 'pending', 'text': 'أضاءت الشاشة من إشعار ولم ألمس الجوال'},
              recorded: {'reason': 'exit_attempt', 'at': '2026-12-14T08:15:00Z', 'decided_at': '2026-12-14T08:16:00Z', 'note': null}),
          exam('s1', 'مختبر فحص المواد', '09'),
        ];
    await _shot(t, RecordScreen(load: load), '22_record');
    await _shot(t, RecordScreen(load: load), '22b_record_large_text', textScale: 1.3);
    await _shot(t, RecordScreen(load: load), '23_record_appeal', act: () => t.tap(find.text('اعتراض على المخالفة')));
  });
}
