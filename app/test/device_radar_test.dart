import 'dart:math' as math;
import 'dart:typed_data';

import 'package:flutter_reactive_ble/flutter_reactive_ble.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:nazaha/core/ble.dart';
import 'package:nazaha/core/device_kind.dart';
import 'package:nazaha/core/device_radar.dart';
import 'package:nazaha/core/distance_calibration.dart';
import 'package:nazaha/core/hall_presence.dart';
import 'package:nazaha/core/signal.dart';
import 'package:nazaha/ui/proctor/hall_scan_screen.dart';

Uint8List apple(int sub) => Uint8List.fromList([0x4C, 0x00, sub, 0x01, 0x00]);

void main() {
  late DateTime now;
  late DeviceRadar r;
  setUp(() {
    DeviceRadar.resetAll();
    now = DateTime(2026, 12, 18, 10);
    r = DeviceRadar(clock: () => now)..bindSession('s1');
  });

  /// Three readings over 1.2 s: the least that counts as a real device.
  void hear(String id, int rssi, {String name = '', Uint8List? md, DeviceRadar? on, bool isNazaha = false}) {
    for (var i = 0; i < 3; i++) {
      (on ?? r).feed(id: id, name: name, rssi: rssi, manufacturerData: md ?? Uint8List(0), isNazaha: isNazaha);
      now = now.add(const Duration(milliseconds: 600));
    }
  }

  List<String> ids() => r.visible().map((d) => d.id).toList();

  test('one or two readings are not enough to list a device', () {
    r.feed(id: 'a', name: '', rssi: -60, manufacturerData: apple(0x10));
    r.feed(id: 'a', name: '', rssi: -60, manufacturerData: apple(0x10));
    r.feed(id: 'a', name: '', rssi: -60, manufacturerData: apple(0x10));
    expect(r.visible(), isEmpty, reason: 'a burst in one instant is a single event');
    hear('a', -60, md: apple(0x10));
    expect(r.visible().single.kind, 'آيفون أو آيباد');
  });

  test('nazaha beacons, weak and invalid signals are skipped', () {
    hear('n', -50, isNazaha: true);
    hear('w', -97);
    hear('z', 0);
    hear('z2', 127);
    expect(r.visible(), isEmpty);
  });

  test('sorted strongest first, a device that left drops out', () {
    hear('far', -76);
    hear('near', -50, name: 'Galaxy Buds2');
    expect(ids(), ['near', 'far']);
    expect(r.visible().first.kind, 'سماعة أذن');
    now = now.add(const Duration(seconds: 9));
    expect(r.visible(), isEmpty);
  });

  test('range decides which devices are listed', () {
    hear('desk', -60);
    hear('hall', -78);
    hear('next-room', -88);
    expect(r.range, RadarRange.hall);
    expect(ids(), ['desk', 'hall']);
    r.range = RadarRange.near;
    expect(ids(), ['desk']);
    r.range = RadarRange.wide;
    expect(ids(), ['desk', 'hall', 'next-room']);
  });

  test('one strong spike does not pull an outside device into the hall', () {
    hear('corridor', -88);
    r.feed(id: 'corridor', name: '', rssi: -55, manufacturerData: Uint8List(0));
    expect(r.visible(), isEmpty);
  });

  test('a device at the edge does not flicker, and leaves once clearly out', () {
    hear('edge', -79);
    hear('edge', -83);
    expect(r.visible(), hasLength(1));
    hear('edge', -90);
    hear('edge', -90);
    expect(r.visible(), isEmpty);
  });

  test('saving the empty hall also hides devices beyond the range', () {
    hear('next-room', -88);
    expect(r.ignoreCurrent(), 1);
    r.range = RadarRange.wide;
    expect(r.visible(), isEmpty);
  });

  test('ignore current devices is kept per session', () {
    hear('proctor-watch', -45, name: 'Apple Watch');
    expect(r.ignoreCurrent(), 1);
    expect(r.visible(), isEmpty);
    final again = DeviceRadar(clock: () => now)..bindSession('s1');
    hear('proctor-watch', -45, name: 'Apple Watch', on: again);
    expect(again.visible(), isEmpty);
    final other = DeviceRadar(clock: () => now)..bindSession('s2');
    hear('proctor-watch', -45, name: 'Apple Watch', on: other);
    expect(other.visible().length, 1);
  });

  test('tracking restarts after a gap', () {
    hear('a', -90);
    now = now.add(const Duration(seconds: 6));
    r.feed(id: 'a', name: '', rssi: -50, manufacturerData: Uint8List(0));
    expect(r.byId('a')!.signal.steady, -50);
    expect(r.byId('a')!.signal.live, -50);
  });

  group('student presence', () {
    late HallPresence p;
    setUp(() => p = HallPresence(clock: () => now));
    void beacon(int id, int rssi) {
      for (var i = 0; i < 3; i++) {
        p.feed(id, rssi);
        now = now.add(const Duration(milliseconds: 600));
      }
    }

    test('in the hall with a distance', () {
      beacon(7, -66);
      expect(p.of(7), Presence.inHall);
      expect(p.label(7), 'حوالي 2 متر');
    });

    test('faint, then silent, never both present', () {
      beacon(7, -92);
      expect(p.of(7), Presence.faint);
      now = now.add(const Duration(minutes: 2));
      expect(p.of(7), Presence.silent);
      expect(p.strength(7), isNull);
      expect(p.label(7), 'آخر إشارة قبل 2 د');
    });

    test('a phone never heard says nothing', () {
      expect(p.of(9), Presence.neverHeard);
      expect(p.label(9), isNull);
    });
  });

  test('shows the broadcast name, and the type under it', () {
    for (var i = 0; i < 2; i++) {
      r.feed(id: 'h', name: 'HONOR X8', rssi: -50, manufacturerData: Uint8List(0));
      r.feed(id: 'u', name: '', rssi: -60, manufacturerData: Uint8List(0));
    }
    expect(r.byId('h')!.title, 'HONOR X8');
    expect(r.byId('h')!.subtitle, 'جوال');
    expect(r.byId('u')!.title, 'جهاز غير معروف');
    expect(r.byId('u')!.subtitle, isNull);
  });

  test('type is worked out again when the maker or name arrives late', () {
    r.feed(id: 'a', name: '', rssi: -60, manufacturerData: Uint8List(0));
    expect(r.byId('a')!.suspicious, isFalse);
    r.feed(id: 'a', name: '', rssi: -60, manufacturerData: Uint8List.fromList([0x75, 0x00]));
    expect(r.byId('a')!.kind, 'جهاز سامسونج');
    expect(r.byId('a')!.suspicious, isTrue);
    r.feed(id: 'a', name: 'Galaxy Buds2', rssi: -60, manufacturerData: Uint8List(0));
    expect(r.byId('a')!.kind, 'سماعة أذن');
  });

  test('every stopped scan state tells the proctor', () {
    for (final h in ScanHealth.values) {
      final silent = h == ScanHealth.running || h == ScanHealth.starting;
      expect(ScanHealthNotice.message(h) == null, silent, reason: h.name);
    }
  });

  group('distance', () {
    tearDown(() => SignalTrack.correction = 0);

    /// Readings from a device at [metresAt] seconds, five a second, with realistic indoor noise.
    SignalTrack simulate(double Function(double t) metresAt, double seconds, int seed) {
      final random = math.Random(seed);
      double noise() => math.sqrt(-2 * math.log(1 - random.nextDouble())) * math.cos(2 * math.pi * random.nextDouble());
      final track = SignalTrack();
      for (var t = 0.0; t <= seconds; t += 0.2) {
        final clean = Distance.oneMetre - 20 * math.log(metresAt(t)) / math.ln10;
        track.add((clean + noise() * 4).round(), now.add(Duration(milliseconds: (t * 1000).round())));
      }
      return track;
    }

    test('text and finder number', () {
      expect(Distance.text(-50), 'أقل من متر');
      expect(Distance.text(-65), 'حوالي 2 متر');
      expect(Distance.text(-90), 'أبعد من 15 متر');
      expect([-40.0, -59.0, -62.5, -75.0, -95.0].map(Distance.number), ['<0.5', '1', '1.5', '6', '+15']);
    });

    test('standing still: the number stays close to the truth', () {
      for (final truth in [1.0, 3.0, 8.0]) {
        final errors = [
          for (var seed = 0; seed < 200; seed++) (Distance.metres(simulate((_) => truth, 8, seed).steady) / truth - 1).abs(),
        ]..sort();
        expect(errors[180], lessThan(0.25), reason: '90% of runs within 25% at $truth m');
      }
    });

    test('walking from 10 m to 1 m: the live number follows and says closer', () {
      var closer = 0;
      final ends = <double>[];
      for (var seed = 0; seed < 200; seed++) {
        final track = simulate((t) => math.max(1, 10 - t), 9, seed);
        if (track.trend == Trend.closer) closer++;
        ends.add(Distance.metres(track.live));
      }
      ends.sort();
      expect(ends[180], lessThan(3));
      expect(closer, greaterThan(150));
    });

    test('calibration makes one metre read as one metre', () {
      SignalTrack track(int rssi) {
        final t = SignalTrack();
        for (var i = 0; i < 4; i++) {
          t.add(rssi, now.add(Duration(seconds: i)));
        }
        return t;
      }

      final c = DistanceCalibration.correctionFor(track(-67))!;
      SignalTrack.correction = c;
      expect(Distance.metres(track(-67).steady), closeTo(1, 0.01));
      // Calibrating twice in the same place changes nothing.
      expect(DistanceCalibration.correctionFor(track(-67)), closeTo(c, 0.01));
      SignalTrack.correction = 0;
      expect(DistanceCalibration.correctionFor(track(-95)), isNull);
    });
  });

  test('headsets are recognised by maker and by service', () {
    Uint8List maker(int id) => Uint8List.fromList([id & 0xFF, id >> 8]);
    expect(DeviceKind.of('', maker(0x009E)), ('سماعة Bose', true, DeviceShape.earbuds));
    expect(DeviceKind.of('', maker(0x09C6)), ('جوال Honor', true, DeviceShape.phone));
    expect(DeviceKind.of('', maker(0x0282)).$1, 'سماعة، ممكن طبية');
    expect(DeviceKind.of('', Uint8List(0), {0x184E}).$1, 'سماعة أذن');
    expect(DeviceKind.of('', Uint8List(0), {0xFE2C}), ('سماعة أو ملحق', true, DeviceShape.earbuds));
    expect(DeviceKind.of('WF-1000XM5', Uint8List(0)).$1, 'سماعة أذن');
    expect(DeviceKind.of('JBL Flip 6', Uint8List(0)).$3, DeviceShape.speaker);
  });

  DiscoveredDevice advert(List<Uuid> services) => DiscoveredDevice(
        id: 'x', name: '', serviceData: const {}, manufacturerData: Uint8List(0), rssi: -60, serviceUuids: services);

  test('service numbers are read in both the iOS and the Android form', () {
    expect(shortServices(advert([Uuid([0xFE, 0x2C])])), {0xFE2C});
    expect(shortServices(advert([Uuid.parse('0000fe2c-0000-1000-8000-00805f9b34fb')])), {0xFE2C});
    expect(shortServices(advert([Uuid.parse(NzBeacon.studentUuid(code: 7, bleId: 3, battery: 50, flags: 1))])), isEmpty);
  });

  test('a beacon reads back what was packed', () {
    final student = NzBeacon.parse(advert([Uuid.parse(NzBeacon.studentUuid(code: 0xABCD, bleId: 300, battery: 77, flags: 3))]))!;
    expect((student.kind, student.code, student.bleId, student.battery, student.flags), (1, 0xABCD, 300, 77, 3));
    final end = DateTime.fromMillisecondsSinceEpoch(1797930000000);
    final proctor = NzBeacon.parse(advert([Uuid.parse(NzBeacon.proctorUuid(code: 65535, status: 2, endsAt: end))]))!;
    expect((proctor.kind, proctor.code, proctor.status, proctor.endsAt), (2, 65535, 2, end));
  });

  test('a state read over the iOS proctor link counts as that student\'s beacon', () {
    final b = NzBeacon.fromLink({'b': 300, 'bat': 77, 'f': 3, 'rssi': -58}, code: 0xABCD)!;
    expect((b.kind, b.code, b.bleId, b.battery, b.flags, b.rssi), (1, 0xABCD, 300, 77, 3, -58));
    expect(NzBeacon.fromLink({'b': 300, 'bat': 77}, code: 1), isNull, reason: 'a cut-off answer is dropped');
  });

  test('classify', () {
    expect(DeviceKind.of('', apple(0x07)).$1, 'سماعة آبل (AirPods أو Beats)');
    expect(DeviceKind.of('', Uint8List.fromList([0x75, 0x00])).$1, 'جهاز سامسونج');
    expect(DeviceKind.of('Mi Band 7', Uint8List(0)).$1, 'ساعة ذكية');
    expect(DeviceKind.of('', Uint8List(0)), ('جهاز غير معروف', false, DeviceShape.other));
    expect(DeviceKind.of('', Uint8List.fromList([0x06, 0x00])), ('لابتوب / كمبيوتر', true, DeviceShape.laptop));
    expect(DeviceKind.of('', Uint8List.fromList([0x06, 0x00, 0x01, 0x2F])).$1, 'لابتوب');
    expect(DeviceKind.of('', Uint8List.fromList([0x06, 0x00, 0x01, 0x09])).$1, 'كمبيوتر مكتبي');
    expect(DeviceKind.of("Mohammad's MacBook Pro", Uint8List(0)).$1, 'لابتوب / كمبيوتر');
    expect(DeviceKind.of('Galaxy Tab S9', Uint8List(0)).$1, 'تابلت');
    expect(DeviceKind.of('iPhone', Uint8List(0)).$1, 'آيفون');
    expect(DeviceKind.of("Bandar's iPhone", Uint8List(0)).$1, 'آيفون');
    expect(DeviceKind.of('JBL Flip 6', Uint8List(0)).$1, 'سماعة');
    expect(DeviceKind.of('Redmi Note 13', Uint8List(0)).$1, 'جوال');
    expect(DeviceKind.of('Samsung TV', Uint8List(0)), ('شاشة / بروجكتر', false, DeviceShape.tv));
    expect(DeviceKind.of('WF-1000XM5', Uint8List(0)).$3, DeviceShape.earbuds);
  });

  test('apple devices are told apart by what they broadcast', () {
    Uint8List ad(List<int> messages) => Uint8List.fromList([0x4C, 0x00, ...messages]);
    expect(DeviceKind.of('', ad([0x07, 0x05, 0x01, 0x0E, 0x20, 0x55, 0x00])), ('سماعة AirPods Pro', true, DeviceShape.earbuds));
    expect(DeviceKind.of('', ad([0x07, 0x03, 0x01, 0x99, 0x20])).$1, 'سماعة آبل (AirPods أو Beats)');
    expect(DeviceKind.of('', ad([0x10, 0x05, 0x03, 0x1C, 0x00, 0x00, 0x00])).$1, 'آيفون أو آيباد');
    expect(DeviceKind.of('', ad([0x10, 0x05, 0x0B, 0x1C, 0x00, 0x00, 0x00])).$1, 'آيفون أو آيباد، شاشته شغّالة');
    expect(DeviceKind.of('', ad([0x10, 0x05, 0x3A, 0x1C, 0x00, 0x00, 0x00])).$1, 'ساعة آبل');
    // Hand-off first, then the message that says more.
    expect(DeviceKind.of('', ad([0x0C, 0x02, 0x00, 0x00, 0x10, 0x02, 0x0E, 0x00])).$1, 'آيفون، عليه مكالمة');
    expect(DeviceKind.of('', ad([0x12, 0x02, 0x00, 0x00])).$1, 'جهاز آبل أو AirTag');
    expect(DeviceKind.of('', ad([0x02, 0x15, ...List.filled(21, 0)])), ('بيكون ثابت', false, DeviceShape.other));
    expect(DeviceKind.of('', ad([0x10, 0x09, 0x03])).$1, 'جهاز آبل', reason: 'a cut-off message is not read');
    expect(DeviceKind.of('', ad([])).$1, 'جهاز آبل');
  });

  test('camera glasses are named', () {
    expect(DeviceKind.of('Ray-Ban | Meta 0A1B', Uint8List(0)), ('نظارة ذكية', true, DeviceShape.other));
    expect(DeviceKind.of('', Uint8List.fromList([0xAB, 0x01, 0x00])).$1, 'جهاز Meta (نظارة ذكية أو خوذة)');
  });

  test('services name trackers, bands and keyboards', () {
    expect(DeviceKind.of('', Uint8List(0), {0xFEED}), ('متعقّب Tile', false, DeviceShape.other));
    expect(DeviceKind.of('', Uint8List(0), {0xFEE0}), ('ساعة أو سوار شاومي', true, DeviceShape.watch));
    expect(DeviceKind.of('', Uint8List(0), {0x1812}), ('كيبورد أو ماوس', true, DeviceShape.other));
    expect(DeviceKind.of('', Uint8List.fromList([0x06, 0x00, 0x01, 0x2F])).$3, DeviceShape.laptop);
    expect(DeviceKind.of('', Uint8List.fromList([0x4C, 0x00, 0x0B, 0x00])).$3, DeviceShape.watch);
  });
}
