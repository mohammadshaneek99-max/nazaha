// App Store screenshots: real screens under a caption, written to screenshots/store/<locale>/<size>/.
// Sizes follow store/app-store.md. Run with `flutter test test/store_screens_test.dart`.
import 'dart:io';
import 'dart:typed_data';
import 'dart:ui' as ui;

import 'package:flutter/foundation.dart';
import 'package:flutter/material.dart';
import 'package:flutter/rendering.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:intl/date_symbol_data_local.dart';
import 'package:nazaha/core/device_radar.dart';
import 'package:nazaha/core/lock_bridge.dart';
import 'package:nazaha/core/proctor_controller.dart';
import 'package:nazaha/core/server_clock.dart';
import 'package:nazaha/core/session_store.dart';
import 'package:nazaha/core/student_controller.dart';
import 'package:nazaha/l10n/l10n.dart';
import 'package:nazaha/ui/proctor/hall_scan_screen.dart';
import 'package:nazaha/ui/proctor/live_view.dart';
import 'package:nazaha/ui/proctor/session_stages.dart';
import 'package:nazaha/ui/shared/visibility_screen.dart';
import 'package:nazaha/ui/student/locked_screen.dart';
import 'package:nazaha/ui/student/student_home.dart';
import 'package:nazaha/ui/theme.dart';
import 'package:shared_preferences/shared_preferences.dart';

/// Pixel sizes App Store Connect accepts for the large and the medium iPhone display.
const _sizes = [Size(1320, 2868), Size(1179, 2556)];

/// The screen is laid out as on a medium iPhone and scaled into the frame.
const _phone = Size(393, 852);
const _pixelRatio = 3.0;
const _lock = MethodChannel('nazaha/lock');

/// Sample names and titles in the language of the screenshot being taken.
String _in(String ar, String en) => AppLanguage.instance.locale == AppLanguage.arabic ? ar : en;

class _Shot {
  final String file;
  final String ar;
  final String en;
  final Widget Function() screen;
  final String role;
  const _Shot(this.file, this.ar, this.en, this.screen, {this.role = 'proctor'});
}

Future<void> _loadFont(String family, List<String> files) async {
  final loader = FontLoader(family);
  for (final f in files) {
    final bytes = File(f).readAsBytesSync();
    loader.addFont(Future.value(ByteData.view(bytes.buffer)));
  }
  await loader.load();
}

SessionData _session(String role) => SessionData(
      token: 'x' * 64,
      deviceId: '00000000-0000-4000-8000-000000000001',
      qrSecret: 'ab' * 32,
      account: Account(
        id: '1',
        role: role,
        fullName: role == 'student' ? _in('محمد الطالب', 'Mohammad Saleh') : _in('د. أحمد المراقب', 'Dr. Ahmad Nasser'),
        number: role == 'student' ? '2021453' : null,
        institutionCode: 'demo',
        institutionName: _in('جامعة تجريبية', 'Demo University'),
      ),
    );

class _Frame extends StatelessWidget {
  final String caption;
  final TextDirection direction;
  final Widget screen;
  const _Frame({required this.caption, required this.direction, required this.screen});

  @override
  Widget build(BuildContext context) {
    final media = MediaQuery.of(context);
    return Material(
      color: Nz.navy,
      child: Column(children: [
        SizedBox(
          height: media.size.height * 0.2,
          child: Padding(
            padding: const EdgeInsets.fromLTRB(28, 40, 28, 8),
            child: Center(
              child: Text(
                caption,
                textAlign: TextAlign.center,
                textDirection: direction,
                style: const TextStyle(color: Colors.white, fontSize: 26, fontWeight: FontWeight.w700, height: 1.4),
              ),
            ),
          ),
        ),
        Expanded(
          child: Padding(
            padding: const EdgeInsets.fromLTRB(28, 0, 28, 32),
            child: FittedBox(
              child: ClipRRect(
                borderRadius: BorderRadius.circular(36),
                child: SizedBox.fromSize(
                  size: _phone,
                  child: MediaQuery(data: media.copyWith(size: _phone), child: screen),
                ),
              ),
            ),
          ),
        ),
      ]),
    );
  }
}

Widget _app(_Shot shot, String locale) => MaterialApp(
      debugShowCheckedModeBanner: false,
      theme: Nz.theme(),
      scrollBehavior: const NzScrollBehavior(),
      locale: Locale(locale),
      supportedLocales: AppLocalizations.supportedLocales,
      localizationsDelegates: AppLocalizations.localizationsDelegates,
      builder: (context, child) => _Frame(
        caption: locale == 'ar' ? shot.ar : shot.en,
        direction: locale == 'ar' ? TextDirection.rtl : TextDirection.ltr,
        screen: child!,
      ),
      home: shot.screen(),
    );

int _crc32(List<int> bytes) {
  var c = 0xFFFFFFFF;
  for (final b in bytes) {
    c ^= b;
    for (var k = 0; k < 8; k++) {
      c = (c & 1) != 0 ? 0xEDB88320 ^ (c >> 1) : c >> 1;
    }
  }
  return c ^ 0xFFFFFFFF;
}

Uint8List _uint32(int v) => (ByteData(4)..setUint32(0, v)).buffer.asUint8List();

/// Encoded here because the engine's PNG always has an alpha channel, which App Store Connect refuses.
Uint8List _opaquePng(Uint8List rgba, int width, int height) {
  final rows = Uint8List(height * (1 + width * 3));
  var o = 0;
  var i = 0;
  for (var y = 0; y < height; y++) {
    rows[o++] = 0;
    for (var x = 0; x < width; x++, i += 4) {
      rows[o++] = rgba[i];
      rows[o++] = rgba[i + 1];
      rows[o++] = rgba[i + 2];
    }
  }
  final out = BytesBuilder()..add(const [0x89, 0x50, 0x4E, 0x47, 0x0D, 0x0A, 0x1A, 0x0A]);
  void chunk(String type, List<int> data) {
    final body = [...type.codeUnits, ...data];
    out
      ..add(_uint32(data.length))
      ..add(body)
      ..add(_uint32(_crc32(body)));
  }

  chunk('IHDR', [..._uint32(width), ..._uint32(height), 8, 2, 0, 0, 0]);
  chunk('IDAT', ZLibCodec().encode(rows));
  chunk('IEND', const []);
  return out.toBytes();
}

Future<void> _render(WidgetTester tester, _Shot shot) async {
  debugDefaultTargetPlatformOverride = TargetPlatform.iOS;
  // Tests draw shadows as solid blocks unless told otherwise.
  debugDisableShadows = false;
  try {
    for (final size in _sizes) {
      for (final locale in const ['ar', 'en']) {
        tester.view.physicalSize = size;
        tester.view.devicePixelRatio = _pixelRatio;
        AppLanguage.instance.use(Locale(locale));
        SessionStore.instance.current = _session(shot.role);
        final key = GlobalKey();
        await tester.runAsync(() async {
          await tester.pumpWidget(RepaintBoundary(key: key, child: _app(shot, locale)));
          for (final e in find.byType(Image).evaluate()) {
            await precacheImage((e.widget as Image).image, e);
          }
          await Future<void>.delayed(const Duration(milliseconds: 200));
        });
        await tester.pump(const Duration(milliseconds: 900));

        final boundary = tester.renderObject<RenderRepaintBoundary>(find.byKey(key));
        final png = await tester.runAsync(() async {
          final image = await boundary.toImage(pixelRatio: _pixelRatio);
          final data = await image.toByteData(format: ui.ImageByteFormat.rawRgba);
          final bytes = _opaquePng(data!.buffer.asUint8List(), image.width, image.height);
          final dimensions = Size(image.width.toDouble(), image.height.toDouble());
          image.dispose();
          return (bytes, dimensions);
        });
        expect(png!.$2, size);
        File('screenshots/store/$locale/${size.width.toInt()}x${size.height.toInt()}/${shot.file}.png')
          ..createSync(recursive: true)
          ..writeAsBytesSync(png.$1);
        await tester.pumpWidget(const SizedBox());
      }
    }
  } finally {
    debugDefaultTargetPlatformOverride = null;
    debugDisableShadows = true;
    AppLanguage.instance.use(AppLanguage.arabic);
    tester.view.reset();
  }
}

Map<String, dynamic> _student(int id, String name, String number, String seat, String status, int battery) => {
      'account_id': '$id', 'full_name': name, 'university_number': number, 'seat': seat,
      'ble_id': id, 'status': status, 'battery': battery, 'violation': false,
    };

Widget _live() {
  final ends = DateTime.now().add(const Duration(minutes: 84));
  final c = ProctorController('s1')
    ..session = HallSession.fromJson({
      'id': 's1', 'status': 'running', 'course_name': _in('مختبر فحص المواد', 'Materials Testing Lab'), 'hall_name': _in('قاعة 104', 'Hall 104'),
      'duration_min': 120, 'ends_at': ends.toUtc().toIso8601String(), 'join_code': '468662', 'ble_code': 14925,
    })
    ..students = [
      HallStudent.fromJson(_student(2, _in('سارة الطالبة', 'Sara Haddad'), '2022118', 'A2', 'screen_opened', 64)),
      HallStudent.fromJson(_student(3, _in('خالد يوسف', 'Khaled Yousef'), '2023104', 'B7', 'phone_moved', 88)),
      HallStudent.fromJson(_student(4, _in('ليان عمر', 'Layan Omar'), '2023119', 'B8', 'asleep', 71)),
      HallStudent.fromJson(_student(1, _in('محمد الطالب', 'Mohammad Saleh'), '2021453', 'A1', 'asleep', 80)),
    ]
    ..redCount = 1;
  c.presence
    ..feed(2, -64)
    ..feed(1, -74);
  return Scaffold(body: LiveView(controller: c));
}

Widget _exam() {
  final ends = DateTime.now().add(const Duration(minutes: 84, seconds: 37));
  final c = StudentController(onSignedOut: () {})
    ..session = StudentSession.fromJson({
      'id': 's1', 'status': 'running', 'course_name': _in('مختبر فحص المواد', 'Materials Testing Lab'), 'hall_name': _in('قاعة 104', 'Hall 104'),
      'ends_at': ends.toUtc().toIso8601String(), 'ble_code': 1, 'duration_min': 120,
    }, {'seat': 'B12', 'ble_id': 3, 'state': 'checked_in', 'status': 'locked'})
    ..native = NativeLockState(locked: true, endsAt: ends, title: _in('مختبر فحص المواد', 'Materials Testing Lab'))
    ..phase = StudentPhase.locked;
  return LockedScreen(controller: c);
}

Widget _nearbyDevices() {
  var now = DateTime(2026, 12, 18, 10);
  final radar = DeviceRadar(clock: () => now)..bindSession('store-radar');
  for (var i = 0; i < 3; i++) {
    radar
      ..feed(id: 'earbuds', name: '', rssi: -48, manufacturerData: Uint8List.fromList([0x4C, 0x00, 0x07, 0x00]))
      ..feed(id: 'watch', name: '', rssi: -66, manufacturerData: Uint8List.fromList([0x4C, 0x00, 0x0B, 0x00]))
      ..feed(id: 'laptop', name: '', rssi: -77, manufacturerData: Uint8List.fromList([0x06, 0x00, 0x01]));
    now = now.add(const Duration(seconds: 1));
  }
  final c = ProctorController('store-radar')
    ..students = [
      for (final (id, name, seat) in [(1, _in('محمد الطالب', 'Mohammad Saleh'), 'A1'), (2, _in('سارة الطالبة', 'Sara Haddad'), 'A2')])
        HallStudent.fromJson({'account_id': '$id', 'full_name': name, 'seat': seat, 'ble_id': id, 'status': 'locked'}),
    ];
  c.presence
    ..feed(2, -64)
    ..feed(1, -74);
  return HallScanScreen(controller: c, radar: radar, startScan: false);
}

Widget _ended() {
  final c = ProctorController('s1')
    ..session = HallSession.fromJson({
      'id': 's1', 'status': 'ended', 'course_name': _in('مختبر فحص المواد', 'Materials Testing Lab'), 'hall_name': _in('قاعة 104', 'Hall 104'),
      'duration_min': 120, 'join_code': '468662', 'ble_code': 14925,
    })
    ..students = [
      HallStudent.fromJson({'account_id': '2', 'full_name': _in('سارة الطالبة', 'Sara Haddad'), 'status': 'finished', 'open_alert': 'screen_opened'}),
      HallStudent.fromJson({'account_id': '3', 'full_name': _in('خالد يوسف', 'Khaled Yousef'), 'status': 'violation', 'violation': true}),
      HallStudent.fromJson({'account_id': '1', 'full_name': _in('محمد الطالب', 'Mohammad Saleh'), 'status': 'finished'}),
    ];
  return Scaffold(body: SafeArea(child: EndedView(controller: c)));
}

/// In the order they are uploaded: the app in use comes first, as guideline 2.3.3 asks.
const _shots = [
  _Shot('1_live', 'المراقب يرى حالة كل طالب لحظة بلحظة', 'The proctor sees every student as it happens', _live),
  _Shot('2_exam', 'شاشة واحدة للطالب: المادة والوقت المتبقي', 'One screen for the student: course and time left', _exam,
      role: 'student'),
  _Shot('3_check_in', 'الدخول من باب القاعة بمسح رمز الطالب', 'Check-in at the hall door with one scan', StudentHome.new,
      role: 'student'),
  _Shot('4_nearby_devices', 'كاشف الأجهزة القريبة داخل القاعة', 'Finds active devices near the seats', _nearbyDevices),
  _Shot('5_what_is_seen', 'الطالب يعرف ما يُرى وما لا يُرى', 'Students are told what is seen and what is not',
      VisibilityScreen.new),
  _Shot('6_decisions', 'التطبيق ينبّه والقرار للمراقب', 'The app alerts. The proctor decides', _ended),
];

void main() {
  setUpAll(() async {
    TestWidgetsFlutterBinding.ensureInitialized();
    SharedPreferences.setMockInitialValues({});
    final m = TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger;
    for (final ch in ['plugins.it_nomads.com/flutter_secure_storage', 'dev.fluttercommunity.plus/battery', 'dev.fluttercommunity.plus/device_info']) {
      m.setMockMethodCallHandler(MethodChannel(ch), (call) async => null);
    }
    m.setMockMethodCallHandler(_lock, (call) async => call.method == 'guidedAccess' ? false : null);
    await initializeDateFormatting();
    await _loadFont('Plex', [
      'assets/fonts/IBMPlexSansArabic-Regular.ttf',
      'assets/fonts/IBMPlexSansArabic-Medium.ttf',
      'assets/fonts/IBMPlexSansArabic-SemiBold.ttf',
      'assets/fonts/IBMPlexSansArabic-Bold.ttf',
    ]);
    final root = Platform.environment['FLUTTER_ROOT'] ?? '';
    await _loadFont('MaterialIcons', ['$root/bin/cache/artifacts/material_fonts/MaterialIcons-Regular.otf']);
  });

  tearDownAll(() {
    TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger.setMockMethodCallHandler(_lock, null);
  });

  for (final shot in _shots) {
    testWidgets('store screenshot ${shot.file}', (t) async {
      // The student's code screen reports the clock as still syncing otherwise.
      ServerClock.sync(DateTime.now().toUtc().toIso8601String());
      addTearDown(() => ServerClock.synced = false);
      await _render(t, shot);
    });
  }
}
