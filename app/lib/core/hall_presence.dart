import 'signal.dart';

enum Presence { neverHeard, inHall, faint, silent }

/// Where each registered student's phone is, by the number its Nazaha beacon carries.
///
/// This is information for the proctor, never a violation: an iPhone stops its beacon when the
/// screen is off, so silence alone does not mean the student left.
class HallPresence {
  HallPresence({DateTime Function()? clock}) : _now = clock ?? DateTime.now;

  final DateTime Function() _now;
  final Map<int, SignalTrack> _tracks = {};

  static const Duration _silentAfter = Duration(seconds: 20);
  static const double _faintBelow = -88; // usually behind a wall or on another floor

  void feed(int bleId, int rssi) {
    if (rssi >= 0) return;
    (_tracks[bleId] ??= SignalTrack()).add(rssi, _now());
  }

  Presence of(int bleId) {
    final t = _tracks[bleId];
    if (t == null) return Presence.neverHeard;
    if (_now().difference(t.lastSeen) > _silentAfter) return Presence.silent;
    return t.confirmed && t.steady < _faintBelow ? Presence.faint : Presence.inHall;
  }

  /// Signal strength for sorting nearest first; null when the phone is not heard now.
  double? strength(int bleId) => switch (of(bleId)) {
        Presence.inHall || Presence.faint => _tracks[bleId]!.steady,
        _ => null,
      };

  /// Line shown beside the student; null when there is nothing to say.
  String? label(int bleId) {
    switch (of(bleId)) {
      case Presence.neverHeard:
        return null;
      case Presence.inHall:
        return 'تقريباً ${SignalTrack.metres(_tracks[bleId]!.steady)}';
      case Presence.faint:
        return 'إشارته ضعيفة، تأكد إنه بالقاعة';
      case Presence.silent:
        final ago = _now().difference(_tracks[bleId]!.lastSeen);
        return ago.inMinutes < 1 ? 'آخر إشارة قبل أقل من دقيقة' : 'آخر إشارة قبل ${ago.inMinutes} د';
    }
  }
}
