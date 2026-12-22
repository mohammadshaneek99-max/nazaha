import 'dart:typed_data';

import 'package:flutter_test/flutter_test.dart';
import 'package:nazaha/core/ble.dart';
import 'package:nazaha/core/device_radar.dart';
import 'package:nazaha/core/hall_presence.dart';
import 'package:nazaha/ui/proctor/hall_scan_screen.dart';

Uint8List apple(int sub) => Uint8List.fromList([0x4C, 0x00, sub, 0x05]);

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
    expect(r.visible().single.kind, 'آيفون أو جهاز آبل');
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
      expect(p.label(7), 'تقريباً 1–3 متر');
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
    expect(r.byId('a')!.kind, 'جوال سامسونج');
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

  test('classify', () {
    expect(DeviceRadar.classify('', apple(0x07)).$1, 'سماعة آبل (AirPods)');
    expect(DeviceRadar.classify('', Uint8List.fromList([0x75, 0x00])).$1, 'جوال سامسونج');
    expect(DeviceRadar.classify('Mi Band 7', Uint8List(0)).$1, 'ساعة ذكية');
    expect(DeviceRadar.classify('', Uint8List(0)), ('جهاز غير معروف', false));
    expect(DeviceRadar.classify('', Uint8List.fromList([0x06, 0x00])), ('لابتوب / كمبيوتر', true));
    expect(DeviceRadar.classify("Mohammad's MacBook Pro", Uint8List(0)).$1, 'لابتوب / كمبيوتر');
    expect(DeviceRadar.classify('Galaxy Tab S9', Uint8List(0)).$1, 'تابلت');
    expect(DeviceRadar.classify('iPhone', Uint8List(0)).$1, 'آيفون');
    expect(DeviceRadar.classify('JBL Flip 6', Uint8List(0)).$1, 'سماعة');
    expect(DeviceRadar.classify('Redmi Note 13', Uint8List(0)).$1, 'جوال');
    expect(DeviceRadar.classify('Samsung TV', Uint8List(0)), ('شاشة / بروجكتر', false));
    expect(DeviceRadar.iconKind('سماعة أذن'), 'earbuds');
    expect(DeviceRadar.iconKind('لابتوب / كمبيوتر'), 'laptop');
    expect(DeviceRadar.iconKind('جهاز غير معروف'), 'other');
  });
}
