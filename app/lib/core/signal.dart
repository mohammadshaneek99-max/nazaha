/// Turns raw Bluetooth readings into something a proctor can trust.
///
/// A single reading swings by 10 dB or more when somebody walks past, so decisions use the median
/// of the last few seconds, and only after several readings agree.
class SignalTrack {
  static const Duration window = Duration(seconds: 6);
  static const Duration _gap = Duration(seconds: 5);
  static const int _minReadings = 3;
  static const Duration _minSpan = Duration(seconds: 1);

  final List<(DateTime, int)> _readings = [];
  double _live = 0;
  bool _confirmed = false;

  /// Follows movement quickly; used by the hot/cold finder.
  double get live => _live;

  /// True once enough readings arrived over enough time to rule out a passing blip.
  bool get confirmed => _confirmed;

  DateTime get lastSeen => _readings.last.$1;

  /// Stable strength; used for distance and for deciding who is in the hall.
  double get steady {
    final s = [for (final r in _readings) r.$2]..sort();
    final mid = s.length ~/ 2;
    return s.length.isOdd ? s[mid].toDouble() : (s[mid - 1] + s[mid]) / 2;
  }

  void add(int rssi, DateTime now) {
    if (_readings.isEmpty || now.difference(lastSeen) > _gap) {
      // Out of earshot for a while: start over instead of mixing in the old position.
      _readings.clear();
      _live = rssi.toDouble();
      _confirmed = false;
    } else {
      _live = _live * 0.65 + rssi * 0.35;
    }
    _readings.add((now, rssi));
    _readings.removeWhere((r) => now.difference(r.$1) > window);
    if (_readings.length >= _minReadings && now.difference(_readings.first.$1) >= _minSpan) _confirmed = true;
  }

  static const double oneMetre = -59;
  static const double threeMetres = -68;

  /// Approximate distance band in metres. A phone inside a bag or behind a body reads farther than it is.
  /// Bands follow free-space loss from about -59 dBm at one metre.
  static String metres(double rssi) {
    if (rssi >= oneMetre) return 'أقل من متر';
    if (rssi >= threeMetres) return '1–3 متر';
    if (rssi >= -76) return '3–7 متر';
    if (rssi >= -83) return '7–15 متر';
    return 'أبعد من 15 متر';
  }
}
