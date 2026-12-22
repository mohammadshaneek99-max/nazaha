import 'dart:math' as math;

enum Trend { closer, away, still }

/// Turns raw Bluetooth readings into something a proctor can trust.
///
/// A single reading swings by 10 dB or more when somebody walks past, so decisions use the median
/// of the last few seconds, and only after several readings agree.
class SignalTrack {
  static const Duration window = Duration(seconds: 6);
  static const Duration _gap = Duration(seconds: 5);
  static const int _minReadings = 3;
  static const Duration _minSpan = Duration(seconds: 1);

  // Kalman filter for the finder: how fast a walking proctor changes the signal (dB² per second),
  // how noisy one reading is (dB²), and the largest jump one reading may claim (dB).
  static const double _walkVariance = 6;
  static const double _readingVariance = 20;
  static const double _maxJump = 12;

  static const Duration _trendSpan = Duration(seconds: 2);
  static const double _trendStep = 3;

  /// Added to every reading; set by [DistanceCalibration] because phones hear at different strengths.
  static double correction = 0;

  final List<(DateTime, double)> _readings = [];
  final List<(DateTime, double)> _history = []; // filtered values, for the trend
  double _live = 0;
  double _variance = _readingVariance;
  bool _confirmed = false;

  /// Follows movement within about a second; used by the finder.
  double get live => _live;

  /// True once enough readings arrived over enough time to rule out a passing blip.
  bool get confirmed => _confirmed;

  DateTime get lastSeen => _readings.last.$1;

  /// Stable strength; used for distance and for deciding who is in the hall.
  double get steady {
    final s = [for (final r in _readings) r.$2]..sort();
    final mid = s.length ~/ 2;
    return s.length.isOdd ? s[mid] : (s[mid - 1] + s[mid]) / 2;
  }

  Trend get trend {
    if (_history.isEmpty) return Trend.still;
    final change = _live - _history.first.$2;
    if (change >= _trendStep) return Trend.closer;
    if (change <= -_trendStep) return Trend.away;
    return Trend.still;
  }

  void add(int rssi, DateTime now) {
    final value = rssi + correction;
    if (_readings.isEmpty || now.difference(lastSeen) > _gap) {
      // Out of earshot for a while: start over instead of mixing in the old position.
      _readings.clear();
      _history.clear();
      _live = value;
      _variance = _readingVariance;
      _confirmed = false;
    } else {
      _variance += _walkVariance * now.difference(lastSeen).inMilliseconds / 1000;
      final gain = _variance / (_variance + _readingVariance);
      _live += gain * (value - _live).clamp(-_maxJump, _maxJump);
      _variance *= 1 - gain;
    }
    _readings.add((now, value));
    _readings.removeWhere((r) => now.difference(r.$1) > window);
    _history.add((now, _live));
    _history.removeWhere((r) => now.difference(r.$1) > _trendSpan);
    if (_readings.length >= _minReadings && now.difference(_readings.first.$1) >= _minSpan) _confirmed = true;
  }
}

/// Distance from signal strength, using free-space loss from [oneMetre].
/// Bodies, bags and walls weaken the signal, so a hidden phone reads farther than it is, not nearer.
abstract final class Distance {
  static const double oneMetre = -59;
  static const double threeMetres = -68.5;
  static const double _limit = 15; // beyond this a small signal change means many metres

  static double metres(double rssi) => math.pow(10, (oneMetre - rssi) / 20).toDouble();

  /// Whole metres, for lists.
  static String text(double rssi) {
    final m = metres(rssi);
    if (m < 1) return 'أقل من متر';
    if (m > _limit) return 'أبعد من ${_limit.round()} متر';
    return 'حوالي ${m.round()} متر';
  }

  /// Number for the finder: half-metre steps up close, whole metres farther away.
  static String number(double rssi) {
    final m = metres(rssi);
    if (m < 0.5) return '<0.5';
    if (m > _limit) return '+${_limit.round()}';
    if (m >= 5) return '${m.round()}';
    final half = (m * 2).round() / 2;
    return half == half.roundToDouble() ? '${half.round()}' : '$half';
  }
}
