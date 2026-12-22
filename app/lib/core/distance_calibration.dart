import 'package:shared_preferences/shared_preferences.dart';

import 'signal.dart';

/// One-time adjustment of this phone's hearing: the proctor stands one metre from a device,
/// and what the phone hears there becomes its "one metre".
abstract final class DistanceCalibration {
  static const _key = 'distance_correction';
  static const double _maxCorrection = 20; // more than this means the device was not at one metre

  static bool get isSet => SignalTrack.correction != 0;

  static Future<void> load() async {
    final p = await SharedPreferences.getInstance();
    SignalTrack.correction = p.getDouble(_key) ?? 0;
  }

  /// Correction that makes [track] read one metre, or null when the reading cannot be trusted.
  static double? correctionFor(SignalTrack track) {
    if (!track.confirmed) return null;
    final uncorrected = track.steady - SignalTrack.correction;
    final c = Distance.oneMetre - uncorrected;
    return c.abs() > _maxCorrection ? null : c;
  }

  static Future<void> save(double correction) async {
    SignalTrack.correction = correction;
    final p = await SharedPreferences.getInstance();
    correction == 0 ? await p.remove(_key) : await p.setDouble(_key, correction);
  }
}
