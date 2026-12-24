import 'dart:async';

import 'package:flutter/foundation.dart';
import 'package:flutter_ble_peripheral/flutter_ble_peripheral.dart';
import 'package:flutter_reactive_ble/flutter_reactive_ble.dart';

import 'client_log.dart';

/// Nazaha beacons are packed into a 128-bit service UUID because iOS does not
/// allow apps to advertise manufacturer data.
///
///   student: 4E 5A 01  code(2)  bleId(2)  battery(1)  flags(1)  00…   flags: bit0 locked, bit1 screen on
///   proctor: 4E 5A 02  code(2)  status(1) endsAt(4, epoch s)    00…   status: 1 preparing, 2 running, 3 ended
///
/// Students advertise natively, from NazahaBeacon.kt and from StudentLink in AppDelegate.swift; the
/// layouts must match.
class NzBeacon {
  final int kind;
  final int code;
  final int bleId;
  final int battery;
  final int flags;
  final int status;
  final DateTime? endsAt;
  final int rssi;

  NzBeacon({
    required this.kind,
    required this.code,
    required this.rssi,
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
          rssi: d.rssi,
        );
      }
      if (b[2] == 0x02) {
        final secs = ByteData.sublistView(Uint8List.fromList(b.sublist(6, 10))).getUint32(0, Endian.big);
        return NzBeacon(
          kind: 2, code: code, status: b[5],
          endsAt: secs == 0 ? null : DateTime.fromMillisecondsSinceEpoch(secs * 1000),
          rssi: d.rssi,
        );
      }
    }
    return null;
  }

  /// A student's state as the iOS proctor link read it over a connection (`LockBridge.linkStates`).
  static NzBeacon? fromLink(Map<String, dynamic> m, {required int code}) {
    final bleId = m['b'], battery = m['bat'], flags = m['f'], rssi = m['rssi'];
    if (bleId is! int || battery is! int || flags is! int || rssi is! int) return null;
    return NzBeacon(kind: 1, code: code, bleId: bleId, battery: battery, flags: flags, rssi: rssi);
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

/// 16-bit service numbers in a broadcast, from both the service list and the service data.
Set<int> shortServices(DiscoveredDevice d) => {
      for (final u in d.serviceUuids.followedBy(d.serviceData.keys))
        if (_shortNumber(u.data) case final int n) n,
    };

const _uuidBase = [0x00, 0x00, 0x10, 0x00, 0x80, 0x00, 0x00, 0x80, 0x5F, 0x9B, 0x34, 0xFB];

/// iOS reports a 16-bit number as two bytes, Android as the full 0000xxxx-0000-1000-8000-00805f9b34fb.
int? _shortNumber(Uint8List b) {
  if (b.length == 2) return (b[0] << 8) | b[1];
  if (b.length == 16 && b[0] == 0 && b[1] == 0 && listEquals(b.sublist(4), _uuidBase)) return (b[2] << 8) | b[3];
  return null;
}

/// Whether the radio is really listening. An empty device list means nothing unless this is [running].
enum ScanHealth { starting, running, radioOff, noPermission, locationOff, unsupported, failed }

class BleService {
  BleService._();
  static final BleService instance = BleService._();

  late final _ble = FlutterReactiveBle();

  /// The phone's Bluetooth switch, for screens that only need to warn about it.
  Stream<bool> get radioOff => _ble.statusStream.map((s) => s == BleStatus.poweredOff).distinct();
  late final _peripheral = FlutterBlePeripheral();
  StreamSubscription<DiscoveredDevice>? _scanSub;
  StreamSubscription<BleStatus>? _statusSub;
  Timer? _statusPoll;
  Timer? _reopen;
  void Function(DiscoveredDevice d)? _onDevice;
  void Function(NzBeacon b)? _onBeacon;
  String? _advertising;
  bool _askedForRadio = false;

  final ValueNotifier<ScanHealth> scanHealth = ValueNotifier(ScanHealth.starting);

  // Android blocks an app that starts more than 5 scans in 30 s, so retries stay well apart.
  static const Duration _retryDelay = Duration(seconds: 8);
  // Android stops delivering results to a scan that has run too long (30 minutes on older versions).
  static const Duration _maxScan = Duration(minutes: 5);

  static ScanHealth healthOf(BleStatus status) => switch (status) {
        BleStatus.ready => ScanHealth.running,
        BleStatus.poweredOff => ScanHealth.radioOff,
        BleStatus.unauthorized => ScanHealth.noPermission,
        BleStatus.locationServicesDisabled => ScanHealth.locationOff,
        BleStatus.unsupported => ScanHealth.unsupported,
        BleStatus.unknown => ScanHealth.starting,
      };

  /// [onDevice] receives every advertisement; [onBeacon] only Nazaha beacons.
  /// The scan opens once the radio is ready and reopens by itself if Bluetooth is toggled.
  /// There is one scan: a second call while it runs only replaces the listeners.
  void startScan({void Function(DiscoveredDevice d)? onDevice, void Function(NzBeacon b)? onBeacon}) {
    _onDevice = onDevice;
    _onBeacon = onBeacon;
    if (_statusSub != null) return;
    scanHealth.value = ScanHealth.starting;
    var locationOff = false;

    void open() {
      _closeScan();
      void onFailure() {
        scanHealth.value = locationOff ? ScanHealth.locationOff : ScanHealth.failed;
        _closeScan();
        _reopen = Timer(_retryDelay, open);
      }

      try {
        scanHealth.value = ScanHealth.running;
        _scanSub = _ble.scanForDevices(withServices: const [], scanMode: ScanMode.lowLatency).listen((d) {
          _onDevice?.call(d);
          final b = NzBeacon.parse(d);
          if (b != null) _onBeacon?.call(b);
        }, onError: (_) => onFailure());
        _reopen = Timer(_maxScan, open);
      } catch (_) {
        onFailure();
      }
    }

    BleStatus? last;
    void onStatus(BleStatus status) {
      if (status == last) return;
      last = status;
      if (status == BleStatus.poweredOff) _advertising = null;
      // Newer Android can scan with location off, so try before reporting it as the cause.
      locationOff = status == BleStatus.locationServicesDisabled;
      if (status == BleStatus.ready || locationOff) {
        open();
      } else {
        _closeScan();
        scanHealth.value = healthOf(status);
      }
    }

    _statusSub = _ble.statusStream.listen(onStatus, onError: (_) {});
    // The stream can miss the first "ready" while the plugin starts, which would leave the scan closed.
    _statusPoll = Timer.periodic(const Duration(seconds: 2), (_) => onStatus(_ble.status));
  }

  void _closeScan() {
    _reopen?.cancel();
    _reopen = null;
    _scanSub?.cancel();
    _scanSub = null;
  }

  void stopScan() {
    _onDevice = null;
    _onBeacon = null;
    _statusSub?.cancel();
    _statusSub = null;
    _statusPoll?.cancel();
    _statusPoll = null;
    _closeScan();
  }

  Future<void> _advertise(String uuid) async {
    final off = _ble.status == BleStatus.poweredOff;
    if (off) _advertising = null; // turning the radio off ends the broadcast for good
    // With the radio off, Android shows a prompt to turn it on: once is enough.
    if (_advertising == uuid || (off && _askedForRadio)) return;
    try {
      if (!off && await _peripheral.isAdvertising) await _peripheral.stop();
      final state = await _peripheral.start(
        advertiseData: AdvertiseData(serviceUuid: uuid, includeDeviceName: false),
        advertiseSettings: AdvertiseSettings(
          advertiseMode: AdvertiseMode.advertiseModeLowLatency,
          txPowerLevel: AdvertiseTxPower.advertiseTxPowerHigh,
          connectable: false,
          timeout: 0,
        ),
      );
      _askedForRadio = state == BluetoothPeripheralState.turnedOff;
      _advertising = _askedForRadio ? null : uuid;
    } catch (_) {
      _advertising = null;
    }
  }

  /// Lets student phones learn the exam state and end time with no network.
  Future<void> advertiseProctor({required int code, required int status, DateTime? endsAt}) =>
      _advertise(NzBeacon.proctorUuid(code: code, status: status, endsAt: endsAt));

  Future<void> stopAdvertising() async {
    _advertising = null;
    try {
      if (await _peripheral.isAdvertising && _ble.status != BleStatus.poweredOff) await _peripheral.stop();
    } catch (e) {
      // A broadcast left running after the exam would be a privacy fault, so this one is reported.
      ClientLog.once('ble_stop_failed', e);
    }
  }
}
