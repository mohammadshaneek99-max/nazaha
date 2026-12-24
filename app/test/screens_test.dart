// Golden screenshots, generated in CI and pushed to the `screenshots` branch.
import 'dart:async';
import 'dart:convert';
import 'dart:io';

import 'package:flutter/foundation.dart';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_localizations/flutter_localizations.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:http/http.dart' as http;
import 'package:http/testing.dart';
import 'package:intl/date_symbol_data_local.dart';
import 'package:nazaha/config.dart';
import 'package:nazaha/core/api.dart';
import 'package:nazaha/core/ble.dart';
import 'package:nazaha/core/device_radar.dart';
import 'package:nazaha/core/lock_bridge.dart';
import 'package:nazaha/core/proctor_controller.dart';
import 'package:nazaha/core/session_store.dart';
import 'package:nazaha/core/student_controller.dart';
import 'package:nazaha/ui/auth/email_code_step.dart';
import 'package:nazaha/ui/auth/login_screen.dart';
import 'package:nazaha/ui/owner/owner_screen.dart';
import 'package:nazaha/ui/proctor/hall_scan_screen.dart';
import 'package:nazaha/ui/proctor/home_model.dart';
import 'package:nazaha/ui/proctor/live_view.dart';
import 'package:nazaha/ui/proctor/no_device_screen.dart';
import 'package:nazaha/ui/proctor/proctor_home.dart';
import 'package:nazaha/ui/proctor/proctor_notices.dart';
import 'package:nazaha/ui/proctor/scan_screen.dart';
import 'package:nazaha/ui/proctor/session_stages.dart';
import 'package:nazaha/ui/shared/account_screen.dart';
import 'package:nazaha/ui/shared/app_menu.dart';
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

/// 390 points wide, the narrowest current iPhone.
const _iphone390 = Size(1170, 2532);

/// [before] and [act] run on the open screen before the picture is taken, to reach a later state.
Future<void> _shot(WidgetTester tester, Widget home, String name,
    {Size size = const Size(1179, 2556),
    double textScale = 1,
    Future<void> Function(WidgetTester t)? before,
    Future<void> Function()? act}) async {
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
  if (before != null || act != null) {
    if (before != null) await before(tester);
    if (act != null) await act();
    // One frame to start a dialog's entrance, one to finish it.
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 900));
  }
  await expectLater(find.byType(MaterialApp), matchesGoldenFile('../screenshots/$name.png'));
  await tester.pumpWidget(const SizedBox());
}

/// What the keystore holds; empty is a phone with nothing saved.
final Map<String, String> _keystore = {};

/// Server answers by function name. A function without one fails, as every request does under `flutter test`.
final Map<String, Object> _answers = {};

Future<http.Response> _serve(http.Request request) async {
  final answer = _answers[request.url.pathSegments.last];
  if (answer == null) return http.Response('', 400);
  return http.Response(jsonEncode(answer), 200, headers: {'content-type': 'application/json; charset=utf-8'});
}

class _FoundStudent extends ProctorController {
  _FoundStudent({this.state}) : super('s1');
  final String? state;
  @override
  Future<Map<String, dynamic>> findStudent(String number) async =>
      {'full_name': 'سارة الطالبة', 'university_number': number, 'faculty': 'كلية الهندسة', 'state': state};
}

class _EndedHall extends ProctorController {
  _EndedHall() : super('s1');
  @override
  Future<SessionSummary> summary() async => SessionSummary.fromJson({
        'session': {'verify_code': 'A1B2C3D4E5F6'},
        'left_early': 1, 'hall_releases': 0, 'extended_min': 10, 'proctors': ['د. أحمد المراقب'],
      });
}

/// iPhone 12 to 14: the narrowest screen the proctor's screens are designed for.
const _narrow = Size(1170, 2532);

void main() {
  setUpAll(() async {
    TestWidgetsFlutterBinding.ensureInitialized();
    SharedPreferences.setMockInitialValues({});
    final m = TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger;
    for (final ch in ['dev.fluttercommunity.plus/battery', 'dev.fluttercommunity.plus/device_info']) {
      m.setMockMethodCallHandler(MethodChannel(ch), (call) async => null);
    }
    m.setMockMethodCallHandler(
      const MethodChannel('plugins.it_nomads.com/flutter_secure_storage'),
      (call) async => call.method == 'read' ? _keystore[(call.arguments as Map)['key']] : null,
    );
    // Api keeps the client it was created with, so the fake has to be in place first.
    http.runWithClient(() => Api.instance, () => MockClient(_serve));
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
    await _shot(t, const LoginScreen(), '1_login', size: _iphone390);
  });

  testWidgets('login with the demo buttons', (t) async {
    AppConfig.microsoftEnabled = true;
    AppConfig.demoButton = true;
    addTearDown(() => AppConfig.microsoftEnabled = AppConfig.demoButton = false);
    await _shot(t, const LoginScreen(), '1d_login_demo', size: _iphone390);
  });

  testWidgets('login another way', (t) async {
    AppConfig.microsoftEnabled = true;
    addTearDown(() => AppConfig.microsoftEnabled = false);
    await _shot(t, const LoginScreen(), '1e_login_other_way', size: _iphone390, before: (t) async {
      await t.tap(find.text('طريقة ثانية للدخول'));
      await t.pump();
    });
  });

  testWidgets('login by address', (t) async {
    addTearDown(t.view.reset);
    await _shot(t, const LoginScreen(), '1b_login_address');
    t.view.viewInsets = const FakeViewPadding(bottom: 1010);
    await _shot(t, const LoginScreen(), '1c_login_keyboard');
  });

  testWidgets('login by emailed code', (t) async {
    Widget step({String? email}) => Scaffold(
          backgroundColor: Colors.white,
          body: SafeArea(
            child: Padding(
              padding: const EdgeInsets.all(24),
              child: EmailCodeStep(
                email: email,
                request: (_) async {},
                verify: (_, __) async => throw ApiError('NZ_BAD_EMAIL_CODE'),
                onSignedIn: (_) async {},
                onOtherWay: () {},
              ),
            ),
          ),
        );
    await _shot(t, step(), '1d_login_code_address');
    await _shot(t, step(email: '20210001@std.uni.edu.jo'), '1e_login_code');
  });

  testWidgets('student', (t) async {
    SessionStore.instance.current = _session('student');
    await _shot(t, const StudentHome(), '2_student');
  });

  testWidgets('proctor', (t) async {
    SessionStore.instance.current = _session('proctor');
    await _shot(t, const ProctorHome(), '3_proctor');
  });

  // His exam is due, one hall ended with alerts still open, and the university is in security test mode.
  testWidgets('proctor home with an exam due', (t) async {
    SessionStore.instance.current = _session('proctor');
    final now = DateTime.now();
    final home = ProctorHomeData.fromJson({
      'security_test': true,
      'sessions': const <dynamic>[],
      'exams': [
        {'id': 'e1', 'course_name': 'مختبر فحص المواد', 'hall_name': 'قاعة 104', 'mine': true, 'duration_min': 120,
         'starts_at': now.add(const Duration(minutes: 20)).toUtc().toIso8601String()},
        {'id': 'e0', 'course_name': 'ميكانيكا التربة', 'hall_name': 'قاعة 210', 'mine': true, 'duration_min': 60, 'session': 'ended',
         'starts_at': now.subtract(const Duration(hours: 3)).toUtc().toIso8601String()},
      ],
      'ended': [
        {'id': 's0', 'course_name': 'ميكانيكا التربة', 'hall_name': 'قاعة 210', 'open_alerts': 2,
         'decide_until': now.add(const Duration(minutes: 12)).toUtc().toIso8601String()},
      ],
    });
    await _shot(t, ProctorHome(initial: home), '3b_proctor_exam_due', size: _narrow);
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

  // Last minutes of an exam in security test mode, on a narrow phone.
  testWidgets('proctor live, last minutes', (t) async {
    SessionStore.instance.current = _session('proctor');
    final ends = DateTime.now().add(const Duration(minutes: 4, seconds: 20));
    final c = ProctorController('s1')
      ..securityTest = true
      ..session = HallSession.fromJson({
        'id': 's1', 'status': 'running', 'course_name': 'مختبر فحص المواد', 'hall_name': 'قاعة 104',
        'duration_min': 120, 'ends_at': ends.toUtc().toIso8601String(), 'join_code': '468662', 'ble_code': 14925,
      })
      ..students = [
        for (final (id, name, status) in [
          ('2', 'سارة الطالبة', 'exit_attempt'),
          ('5', 'عبد الرحمن عبد الله الخطيب', 'offline'),
          ('3', 'خالد يوسف', 'app_covered'),
          ('6', 'ليان عمر', 'unseen'),
          ('7', 'نور حداد', 'violation'),
          ('1', 'محمد الطالب', 'asleep'),
          ('8', 'يزن سالم', 'no_device'),
        ])
          HallStudent.fromJson({
            'account_id': id, 'full_name': name, 'university_number': '202211$id', 'status': status, 'violation': status == 'violation',
          }),
      ];
    await _shot(
      t,
      Scaffold(
        body: SafeArea(
          child: Column(children: [
            const SecurityTestStrip(),
            Expanded(child: LiveView(controller: c, onExtend: () {})),
          ]),
        ),
      ),
      '6b_proctor_live_last_minutes',
      size: _narrow,
    );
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

  // Before the start: two phones not ready, and the readiness card with a problem to fix.
  testWidgets('preparing', (t) async {
    SessionStore.instance.current = _session('proctor');
    final m = TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger;
    const permissions = MethodChannel('flutter.baseflow.com/permissions/methods');
    m.setMockMethodCallHandler(permissions, (call) async => call.method == 'checkPermissionStatus' ? 1 : null);
    addTearDown(() => m.setMockMethodCallHandler(permissions, null));
    final c = hall('preparing', [
      {'account_id': '2', 'full_name': 'سارة الطالبة', 'status': 'not_locked'},
      {'account_id': '3', 'full_name': 'خالد يوسف', 'status': 'screen_opened'},
      for (var i = 4; i < 40; i++) {'account_id': '$i', 'full_name': 'طالب $i', 'status': 'ready'},
    ])
      ..securityTest = true;
    await _shot(
      t,
      Scaffold(
        appBar: AppBar(title: const Text('مختبر فحص المواد - قاعة 104')),
        body: SafeArea(
          child: Column(children: [
            const SecurityTestStrip(),
            Expanded(child: PreparingView(controller: c, busy: false, onStart: () {})),
          ]),
        ),
      ),
      '16_preparing',
      size: _narrow,
    );
  });

  testWidgets('ended with undecided alerts', (t) async {
    SessionStore.instance.current = _session('proctor');
    final c = _EndedHall()
      ..session = HallSession.fromJson({
        'id': 's1', 'status': 'ended', 'course_name': 'مختبر فحص المواد', 'hall_name': 'قاعة 104', 'duration_min': 120,
        'ends_at': DateTime.now().subtract(const Duration(minutes: 5)).toUtc().toIso8601String(),
        'join_code': '468662', 'ble_code': 14925,
      })
      ..students = [
        for (final s in [
          {'account_id': '2', 'full_name': 'سارة الطالبة', 'status': 'finished', 'open_alert': 'screen_opened'},
          {'account_id': '3', 'full_name': 'خالد يوسف', 'status': 'violation', 'violation': true},
          {'account_id': '4', 'full_name': 'ليان عمر', 'status': 'finished', 'excused': true},
          {'account_id': '5', 'full_name': 'يزن سالم', 'status': 'no_device'},
          {'account_id': '1', 'full_name': 'محمد الطالب', 'status': 'finished'},
        ])
          HallStudent.fromJson(s),
      ];
    await _shot(t, Scaffold(body: SafeArea(child: EndedView(controller: c))), '11_ended', size: _narrow);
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
    await t.pumpWidget(_app(NoDeviceScreen(controller: _FoundStudent(state: 'checked_in'))));
    await t.enterText(find.byType(TextField), '2022118');
    await t.tap(find.text('ابحث'));
    await t.pump(const Duration(seconds: 1));
    await t.tap(find.text('جواله معطّل'));
    await t.pump();
    await t.pump(const Duration(seconds: 1));
    await expectLater(find.byType(MaterialApp), matchesGoldenFile('../screenshots/14_no_device.png'));
    await t.pumpWidget(const SizedBox());
  });

  // The question behind a violation and behind the hall release.
  testWidgets('reason dialogs', (t) async {
    Future<void> shot(String name, Future<String?> Function(BuildContext) open) async {
      t.view.physicalSize = _narrow;
      t.view.devicePixelRatio = 3;
      await t.pumpWidget(_app(Scaffold(
        body: Builder(builder: (context) => TextButton(onPressed: () => open(context), child: const Text('open'))),
      )));
      await t.tap(find.text('open'));
      await t.pump();
      await t.pump(const Duration(seconds: 1));
      await expectLater(find.byType(MaterialApp), matchesGoldenFile('../screenshots/$name.png'));
      await t.pumpWidget(const SizedBox());
    }

    await shot(
      '17_violation_reason',
      (context) => askReason(
        context,
        title: 'تسجيل مخالفة',
        body: 'المخالفة تروح للعمادة باسم سارة الطالبة. شو شفت؟',
        choices: LiveView.violationReasons,
        hint: 'ملاحظة للعمادة (اختياري)',
        ok: 'تسجيل',
        danger: true,
      ),
    );
    await shot(
      '18_hall_release',
      (context) => askReason(
        context,
        title: 'طوارئ: فكّ كل الجوالات',
        body: 'كل جوالات القاعة بتطلع من وضع الامتحان هلأ. الجلسة بتضل مفتوحة، وإذا كمّل الامتحان بتمسح الطلاب من جديد. السبب بينكتب بالمحضر.',
        choices: const ['إنذار حريق أو إخلاء', 'حالة صحية', 'خطأ بالقاعة أو المادة'],
        ok: 'فكّ الجوالات',
        required: true,
        danger: true,
      ),
    );
  });

  testWidgets('device finder', (t) async {
    SessionStore.instance.current = _session('proctor');
    await _shot(t, DeviceFinderScreen(radar: demoRadar(), deviceId: 'buds'), '10_device_finder');
  });

  testWidgets('menu', (t) async {
    SessionStore.instance.current = _session('student');
    _keystore['nz_owner_token'] = 'x' * 64;
    addTearDown(_keystore.clear);
    await _shot(t, const Scaffold(body: AppMenu()), '25_menu');
  });

  testWidgets('account', (t) async {
    SessionStore.instance.current = _session('student');
    await _shot(t, const AccountScreen(), '26_account');
  });

  testWidgets('owner console', (t) async {
    _keystore['nz_owner_token'] = 'x' * 64;
    _answers['nz_owner_overview'] = {
      'institutions': [
        {
          'id': 'i1', 'code': 'uni', 'name': 'جامعة المثال', 'email_domain': 'uni.example', 'ms_enabled': true,
          'security_test': false, 'last_session_at': '2026-01-15T09:00:00Z',
          'students': 1200, 'active_students': 310, 'sessions': 18, 'violations': 4, 'proctors': 22,
          'admins': [
            {'id': 'a1', 'full_name': 'د. أحمد المدير', 'email': 'admin@uni.example', 'role': 'admin', 'active': true},
            {'id': 'a2', 'full_name': 'د. سارة العميدة', 'email': 'dean@uni.example', 'role': 'dean', 'active': false},
          ],
        },
        {
          'id': 'i2', 'code': 'demo', 'name': 'جامعة تجريبية', 'security_test': true,
          'students': 40, 'active_students': 12, 'sessions': 3, 'violations': 1, 'proctors': 2,
        },
      ],
    };
    addTearDown(() {
      _keystore.clear();
      _answers.clear();
    });
    await _shot(t, const OwnerScreen(), '24_owner', size: const Size(1179, 5400));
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
