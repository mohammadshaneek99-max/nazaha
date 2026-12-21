import 'dart:async';
import 'dart:typed_data';

import 'package:flutter_ble_peripheral/flutter_ble_peripheral.dart';
import 'package:flutter_reactive_ble/flutter_reactive_ble.dart';

/// Nazaha beacons are packed into a 128-bit service UUID because iOS does not
/// allow apps to advertise manufacturer data.
///
///   student: 4E 5A 01  code(2)  bleId(2)  battery(1)  flags(1)  00…   flags: bit0 locked, bit1 screen on
///   proctor: 4E 5A 02  code(2)  status(1) endsAt(4, epoch s)    00…   status: 1 preparing, 2 running, 3 ended
///
/// Mirrored in NazahaBeacon.kt and NazahaLock.swift; change all three together.
class NzBeacon {
  final int kind;
  final int code;
  final int bleId;
  final int battery;
  final int flags;
  final int status;
  final DateTime? endsAt;
  final int rssi;
  final String deviceId;

  NzBeacon({
    required this.kind,
    required this.code,
    required this.rssi,
    required this.deviceId,
    this.bleId = 0,
    this.battery = 0,
    this.flags = 0,
    this.status = 0,
    this.endsAt,
  });

  static NzBeacon? parse(DiscoveredDevice d) {
    for (final u in d.serviceUuids) {
      final b = u.data;
      if (b.length != 16 || b[0] != 0x4E || b[1] != 0x5A) continue;
      final code = (b[3] << 8) | b[4];
      if (b[2] == 0x01) {
        return NzBeacon(
          kind: 1, code: code, bleId: (b[5] << 8) | b[6], battery: b[7], flags: b[8],
          rssi: d.rssi, deviceId: d.id,
        );
      }
      if (b[2] == 0x02) {
        final secs = ByteData.sublistView(Uint8List.fromList(b.sublist(6, 10))).getUint32(0, Endian.big);
        return NzBeacon(
          kind: 2, code: code, status: b[5],
          endsAt: secs == 0 ? null : DateTime.fromMillisecondsSinceEpoch(secs * 1000),
          rssi: d.rssi, deviceId: d.id,
        );
      }
    }
    return null;
  }

  static String uuidFromBytes(List<int> bytes) {
    final b = List<int>.filled(16, 0)..setRange(0, bytes.length, bytes);
    final h = b.map((e) => e.toRadixString(16).padLeft(2, '0')).join();
    return '${h.substring(0, 8)}-${h.substring(8, 12)}-${h.substring(12, 16)}-${h.substring(16, 20)}-${h.substring(20)}';
  }

  static String proctorUuid({required int code, required int status, DateTime? endsAt}) {
    final s = (endsAt?.millisecondsSinceEpoch ?? 0) ~/ 1000;
    return uuidFromBytes([
      0x4E, 0x5A, 0x02, (code >> 8) & 0xFF, code & 0xFF, status & 0xFF,
      (s >> 24) & 0xFF, (s >> 16) & 0xFF, (s >> 8) & 0xFF, s & 0xFF,
    ]);
  }

  static String studentUuid({required int code, required int bleId, required int battery, required int flags}) {
    return uuidFromBytes([
      0x4E, 0x5A, 0x01, (code >> 8) & 0xFF, code & 0xFF,
      (bleId >> 8) & 0xFF, bleId & 0xFF, battery.clamp(0, 100), flags & 0xFF,
    ]);
  }
}

class BleService {
  BleService._();
  static final BleService instance = BleService._();

  late final _ble = FlutterReactiveBle();
  late final _peripheral = FlutterBlePeripheral();
  StreamSubscription<DiscoveredDevice>? _scanSub;
  String? _advertising;

  /// [onDevice] receives every advertisement; [onBeacon] only Nazaha beacons.
  void startScan({void Function(DiscoveredDevice d)? onDevice, void Function(NzBeacon b)? onBeacon}) {
    stopScan();
    try {
      _scanSub = _ble.scanForDevices(withServices: const [], scanMode: ScanMode.lowLatency).listen((d) {
        onDevice?.call(d);
        final b = NzBeacon.parse(d);
        if (b != null) onBeacon?.call(b);
      }, onError: (_) {});
    } catch (_) {}
  }

  void stopScan() {
    _scanSub?.cancel();
    _scanSub = null;
  }

  Future<void> _advertise(String uuid) async {
    if (_advertising == uuid) return;
    try {
      if (await _peripheral.isAdvertising) await _peripheral.stop();
      await _peripheral.start(
        advertiseData: AdvertiseData(serviceUuid: uuid, includeDeviceName: false),
        advertiseSettings: AdvertiseSettings(
          advertiseMode: AdvertiseMode.advertiseModeLowLatency,
          txPowerLevel: AdvertiseTxPower.advertiseTxPowerHigh,
          connectable: false,
          timeout: 0,
        ),
      );
      _advertising = uuid;
    } catch (_) {
      _advertising = null;
    }
  }

  /// Lets student phones learn the exam state and end time with no network.
  Future<void> advertiseProctor({required int code, required int status, DateTime? endsAt}) =>
      _advertise(NzBeacon.proctorUuid(code: code, status: status, endsAt: endsAt));

  /// Used on iOS in the foreground; Android advertises from the native service, even screen-off.
  Future<void> advertiseStudent({required int code, required int bleId, required int battery, required int flags}) =>
      _advertise(NzBeacon.studentUuid(code: code, bleId: bleId, battery: battery, flags: flags));

  Future<void> stopAdvertising() async {
    _advertising = null;
    try {
      if (await _peripheral.isAdvertising) await _peripheral.stop();
    } catch (_) {}
  }
}
