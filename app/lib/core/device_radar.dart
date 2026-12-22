import 'package:flutter/foundation.dart';

/// Aggregates nearby Bluetooth advertisements, strongest first.
///
/// Known limits (also stated to the proctor on screen):
///  - Powered-off devices or devices with Bluetooth off are invisible here; the sweep covers part of that.
///  - Phones rotate their address, so one device can appear twice within ~15 min.
///  - A locked student phone can emit non-Nazaha advertisements too: the list guides a search, it is not a verdict.
class RadarDevice {
  final String id;
  String name;
  String kind;
  bool suspicious; // phones, earbuds, watches
  double rssi; // smoothed
  int best;
  int hits = 0;
  DateTime lastSeen;

  RadarDevice({
    required this.id,
    required this.name,
    required this.kind,
    required this.suspicious,
    required this.rssi,
    required this.best,
    required this.lastSeen,
  });

  /// The name the device broadcasts, or its type when it sends none.
  String get title => name.isEmpty ? kind : name;

  /// Type line under [title]; null when it would only repeat it.
  String? get subtitle => name.isEmpty || kind == name ? null : kind;

  /// Rough distance from RSSI; bodies and furniture attenuate the signal, so treat it as an estimate.
  String get distance {
    if (rssi >= -55) return 'قريب جداً';
    if (rssi >= -70) return 'قريب';
    if (rssi >= -82) return 'متوسط';
    return 'بعيد';
  }

  /// 0 (far) to 1 (touching).
  double get level => ((rssi + 95) / 60).clamp(0.0, 1.0);
}

class DeviceRadar extends ChangeNotifier {
  DeviceRadar({DateTime Function()? clock}) : _now = clock ?? DateTime.now;

  final DateTime Function() _now;
  final Map<String, RadarDevice> _all = {};

  /// Devices present before students arrived (projector, proctor's own gear), kept per session.
  static final Map<String, Set<String>> _ignoredBySession = {};
  String _session = '';
  Set<String> get _ignored => _ignoredBySession.putIfAbsent(_session, () => <String>{});

  static const int minRssi = -92; // weaker is usually outside the hall
  static const Duration stale = Duration(seconds: 12);
  static const String unknownKind = 'جهاز غير معروف';
  static const int minHits = 2; // filters one-off noise

  void bindSession(String sessionId) => _session = sessionId;

  int get ignoredCount => _ignored.length;

  /// Nazaha beacons (students, other proctors) are excluded.
  void feed({
    required String id,
    required String name,
    required int rssi,
    required Uint8List manufacturerData,
    bool isNazaha = false,
  }) {
    if (isNazaha || rssi < minRssi || rssi >= 0) return;
    final now = _now();
    final d = _all[id];
    if (d == null) {
      final c = classify(name, manufacturerData);
      _all[id] = RadarDevice(
        id: id, name: name, kind: c.$1, suspicious: c.$2,
        rssi: rssi.toDouble(), best: rssi, lastSeen: now,
      )..hits = 1;
    } else {
      // Restart smoothing after a gap instead of dragging a stale reading along.
      final fresh = now.difference(d.lastSeen) > const Duration(seconds: 5);
      d.rssi = fresh ? rssi.toDouble() : d.rssi * 0.65 + rssi * 0.35;
      if (rssi > d.best) d.best = rssi;
      d.hits++;
      d.lastSeen = now;
      // The first packet often lacks the name or the maker; classify again when they arrive.
      final gotName = name.isNotEmpty && d.name.isEmpty;
      final gotMaker = manufacturerData.isNotEmpty && d.kind == unknownKind;
      if (gotName || gotMaker) {
        if (gotName) d.name = name;
        final c = classify(d.name, manufacturerData);
        d
          ..kind = c.$1
          ..suspicious = c.$2;
      }
    }
    notifyListeners();
  }

  RadarDevice? byId(String id) => _all[id];

  bool isFresh(RadarDevice d) => _now().difference(d.lastSeen) <= stale;

  List<RadarDevice> visible() {
    final now = _now();
    _all.removeWhere((_, d) => now.difference(d.lastSeen) > const Duration(minutes: 2));
    final list = _all.values
        .where((d) => d.hits >= minHits && now.difference(d.lastSeen) <= stale && !_ignored.contains(d.id))
        .toList()
      ..sort((a, b) => b.rssi.compareTo(a.rssi));
    return list;
  }

  /// "Hall is empty": ignore everything visible right now.
  int ignoreCurrent() {
    final v = visible();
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

  @visibleForTesting
  static void resetAll() => _ignoredBySession.clear();

  /// Best-effort device type from name and manufacturer data.
  /// Labels name the device only, never the detection method.
  static (String, bool) classify(String name, Uint8List md) {
    final n = name.toLowerCase();
    if (RegExp(r'airpods|buds|earbud|headphone|headset|earphone|سماع').hasMatch(n)) return ('سماعة أذن', true);
    if (RegExp(r'watch|band|ساعة|fitbit|amazfit').hasMatch(n)) return ('ساعة ذكية', true);
    if (RegExp(r'iphone').hasMatch(n)) return ('آيفون', true);
    if (RegExp(r'ipad|\btab\b|tablet|galaxy tab|matepad').hasMatch(n)) return ('تابلت', true);
    if (RegExp(r'macbook|imac|laptop|notebook|desktop|\bpc\b|thinkpad|surface|vivobook|zenbook|ideapad|inspiron|latitude|pavilion|elitebook|galaxy book|legion|rog|predator|aspire|dell|lenovo|\bhp\b|asus|acer|msi').hasMatch(n)) {
      return ('لابتوب / كمبيوتر', true);
    }
    if (RegExp(r'speaker|jbl|soundbar|boombox|سبيكر').hasMatch(n)) return ('سماعة', true);
    if (RegExp(r'\btv\b|television|bravia|projector|بروجكتر|شاشة').hasMatch(n)) return ('شاشة / بروجكتر', false);
    if (RegExp(r'galaxy|redmi|xiaomi|poco|pixel|oppo|vivo|realme|infinix|tecno|huawei|honor|oneplus|nokia|motorola|phone').hasMatch(n)) {
      return ('جوال', true);
    }
    if (md.length >= 2) {
      final company = md[0] | (md[1] << 8);
      switch (company) {
        case 0x004C:
          final sub = md.length >= 3 ? md[2] : 0;
          if (sub == 0x07) return ('سماعة آبل (AirPods)', true);
          if (sub == 0x10 || sub == 0x0C || sub == 0x0F) return ('آيفون أو جهاز آبل', true);
          if (sub == 0x12) return ('جهاز آبل (قريب)', true);
          return ('جهاز آبل', true);
        case 0x0075:
          return ('جوال سامسونج', true);
        case 0x00E0:
          return ('جوال أندرويد', true);
        case 0x038F:
          return ('جوال شاومي', true);
        case 0x027D:
          return ('جوال هواوي', true);
        case 0x0006:
          return ('لابتوب / كمبيوتر', true);
      }
    }
    if (name.isNotEmpty) return (name, false);
    return (unknownKind, false);
  }

  static String iconKind(String kind) {
    if (kind.contains('سماعة أذن') || kind.contains('AirPods')) return 'earbuds';
    if (kind.contains('سماعة')) return 'speaker';
    if (kind.contains('ساعة')) return 'watch';
    if (kind.contains('لابتوب')) return 'laptop';
    if (kind.contains('تابلت')) return 'tablet';
    if (kind.contains('شاشة')) return 'tv';
    if (kind.contains('آيفون') || kind.contains('جوال') || kind.contains('آبل')) return 'phone';
    return 'other';
  }
}
