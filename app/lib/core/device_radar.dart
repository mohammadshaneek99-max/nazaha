import 'package:flutter/foundation.dart';

import '../l10n/l10n.dart';
import 'device_kind.dart';
import 'signal.dart';

/// How far the hall scan reaches, as the weakest signal it lists. A wall or floor costs as much signal
/// as many metres of open air, which is what keeps other rooms and storeys out.
enum RadarRange {
  near(-70),
  hall(-80),
  wide(-92);

  const RadarRange(this.minRssi);
  final int minRssi;

  String get label => switch (this) {
        near => tr.radarNear,
        hall => tr.radarHall,
        wide => tr.radarWide,
      };
}

class RadarDevice {
  final String id;
  String name;
  String kind;
  bool suspicious; // phones, earbuds, watches
  DeviceShape shape;
  final SignalTrack signal = SignalTrack();
  bool inRange = false;

  RadarDevice({
    required this.id,
    required this.name,
    required this.kind,
    required this.suspicious,
    required this.shape,
  });

  /// The name the device broadcasts, or its type when it sends none.
  String get title => name.isEmpty ? kind : name;

  /// Type line under [title]; null when it would only repeat it.
  String? get subtitle => name.isEmpty || kind == name ? null : kind;

  String get distance => Distance.text(signal.steady);
  bool get isTouching => signal.steady >= Distance.oneMetre;
  bool get isClose => signal.steady >= Distance.threeMetres;

  /// 0 (far) to 1 (touching): [level] is stable for the list, [liveLevel] follows the finder's movement.
  double get level => _level(signal.steady);
  double get liveLevel => _level(signal.live);
  static double _level(double rssi) => ((rssi + 95) / 60).clamp(0.0, 1.0);
}

/// Nearby Bluetooth devices, strongest first. The list guides a search, it is not a verdict:
/// switched-off devices are invisible, and one phone can appear twice because phones rotate their address.
class DeviceRadar extends ChangeNotifier {
  DeviceRadar({DateTime Function()? clock}) : _now = clock ?? DateTime.now;

  final DateTime Function() _now;
  final Map<String, RadarDevice> _all = {};

  /// Devices present before students arrived (projector, proctor's own gear), kept per session.
  static final Map<String, Set<String>> _ignoredBySession = {};
  String _session = '';
  Set<String> get _ignored => _ignoredBySession.putIfAbsent(_session, () => <String>{});

  /// Kept while the app runs, so the proctor sets it once per hall.
  static RadarRange _range = RadarRange.hall;
  RadarRange get range => _range;
  set range(RadarRange value) {
    _range = value;
    for (final d in _all.values) {
      d.inRange = d.signal.steady >= value.minRssi;
    }
    notifyListeners();
  }

  // A listed device must fade this much below the limit to leave, so it does not flicker at the edge.
  static const int _exitMargin = 4;

  void _updateRange(RadarDevice d) {
    d.inRange = d.signal.steady >= (d.inRange ? _range.minRssi - _exitMargin : _range.minRssi);
  }

  static const Duration stale = Duration(seconds: 8);

  void bindSession(String sessionId) => _session = sessionId;

  int get ignoredCount => _ignored.length;

  /// Nazaha beacons (students, other proctors) are excluded.
  void feed({
    required String id,
    required String name,
    required int rssi,
    required Uint8List manufacturerData,
    Set<int> services = const {},
    bool isNazaha = false,
  }) {
    if (isNazaha || rssi >= 0) return;
    final now = _now();
    var d = _all[id];
    if (d == null) {
      final c = DeviceKind.of(name, manufacturerData, services);
      d = RadarDevice(id: id, name: name, kind: c.$1, suspicious: c.$2, shape: c.$3)..signal.add(rssi, now);
      _all[id] = d;
    } else {
      d.signal.add(rssi, now);
      // The first packet often lacks the name or the maker; classify again when they arrive.
      final gotName = name.isNotEmpty && d.name.isEmpty;
      final gotMaker = (manufacturerData.isNotEmpty || services.isNotEmpty) && d.kind == DeviceKind.unknown;
      if (gotName || gotMaker) {
        if (gotName) d.name = name;
        final c = DeviceKind.of(d.name, manufacturerData, services);
        d
          ..kind = c.$1
          ..suspicious = c.$2
          ..shape = c.$3;
      }
    }
    _updateRange(d);
    notifyListeners();
  }

  RadarDevice? byId(String id) => _all[id];

  bool isFresh(RadarDevice d) => _now().difference(d.signal.lastSeen) <= stale;

  /// Heard recently and not ignored, at any distance.
  Iterable<RadarDevice> _present() {
    final now = _now();
    _all.removeWhere((_, d) => now.difference(d.signal.lastSeen) > const Duration(minutes: 2));
    return _all.values
        .where((d) => d.signal.confirmed && isFresh(d) && !_ignored.contains(d.id));
  }

  List<RadarDevice> visible() =>
      _present().where((d) => d.inRange).toList()..sort((a, b) => b.signal.steady.compareTo(a.signal.steady));

  /// "Hall is empty": ignore everything heard right now, including devices beyond the range,
  /// so they stay hidden if the range is widened or the proctor walks closer.
  int ignoreCurrent() {
    final v = _present().toList();
    _ignored.addAll(v.map((d) => d.id));
    notifyListeners();
    return v.length;
  }

  void ignore(String id) {
    _ignored.add(id);
    notifyListeners();
  }

  void clearIgnored() {
    _ignored.clear();
    notifyListeners();
  }

  /// Forgets what was heard; called after calibration so old and new readings do not mix.
  void clearHeard() {
    _all.clear();
    notifyListeners();
  }

  @visibleForTesting
  static void resetAll() {
    _ignoredBySession.clear();
    _range = RadarRange.hall;
  }
}
