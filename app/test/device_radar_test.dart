import 'dart:typed_data';

import 'package:flutter_test/flutter_test.dart';
import 'package:nazaha/core/device_radar.dart';

Uint8List apple(int sub) => Uint8List.fromList([0x4C, 0x00, sub, 0x05]);

void main() {
  late DateTime now;
  late DeviceRadar r;
  setUp(() {
    DeviceRadar.resetAll();
    now = DateTime(2026, 12, 18, 10);
    r = DeviceRadar(clock: () => now)..bindSession('s1');
  });

  test('device needs two hits before it shows', () {
    r.feed(id: 'a', name: '', rssi: -60, manufacturerData: apple(0x10));
    expect(r.visible(), isEmpty);
    r.feed(id: 'a', name: '', rssi: -60, manufacturerData: apple(0x10));
    expect(r.visible().single.kind, 'آيفون أو جهاز آبل');
  });

  test('nazaha beacons, weak and invalid signals are skipped', () {
    for (var i = 0; i < 3; i++) {
      r.feed(id: 'n', name: '', rssi: -50, manufacturerData: Uint8List(0), isNazaha: true);
      r.feed(id: 'w', name: '', rssi: -97, manufacturerData: Uint8List(0));
      r.feed(id: 'z', name: '', rssi: 0, manufacturerData: Uint8List(0));
      r.feed(id: 'z2', name: '', rssi: 127, manufacturerData: Uint8List(0));
    }
    expect(r.visible(), isEmpty);
  });

  test('sorted strongest first, stale devices drop out', () {
    for (var i = 0; i < 2; i++) {
      r.feed(id: 'far', name: '', rssi: -85, manufacturerData: Uint8List(0));
      r.feed(id: 'near', name: 'Galaxy Buds2', rssi: -50, manufacturerData: Uint8List(0));
    }
    expect(r.visible().map((d) => d.id), ['near', 'far']);
    expect(r.visible().first.kind, 'سماعة أذن');
    now = now.add(const Duration(seconds: 13));
    expect(r.visible(), isEmpty);
  });

  test('ignore current devices is kept per session', () {
    for (var i = 0; i < 2; i++) {
      r.feed(id: 'proctor-watch', name: 'Apple Watch', rssi: -45, manufacturerData: Uint8List(0));
    }
    expect(r.ignoreCurrent(), 1);
    expect(r.visible(), isEmpty);
    final again = DeviceRadar(clock: () => now)..bindSession('s1');
    for (var i = 0; i < 2; i++) {
      again.feed(id: 'proctor-watch', name: 'Apple Watch', rssi: -45, manufacturerData: Uint8List(0));
    }
    expect(again.visible(), isEmpty);
    final other = DeviceRadar(clock: () => now)..bindSession('s2');
    for (var i = 0; i < 2; i++) {
      other.feed(id: 'proctor-watch', name: 'Apple Watch', rssi: -45, manufacturerData: Uint8List(0));
    }
    expect(other.visible().length, 1);
  });

  test('smoothing restarts after a gap', () {
    r.feed(id: 'a', name: '', rssi: -90, manufacturerData: Uint8List(0));
    r.feed(id: 'a', name: '', rssi: -90, manufacturerData: Uint8List(0));
    now = now.add(const Duration(seconds: 6));
    r.feed(id: 'a', name: '', rssi: -50, manufacturerData: Uint8List(0));
    expect(r.byId('a')!.rssi, -50);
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
