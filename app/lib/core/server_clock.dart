/// Server-aligned clock, so changing the device time cannot shorten an exam.
class ServerClock {
  static Duration _offset = Duration.zero;
  static bool synced = false;

  static DateTime now() => DateTime.now().add(_offset);

  /// Between this phone's clock, which may be set wrong, and the server's.
  static DateTime toServer(DateTime device) => device.add(_offset);
  static DateTime toDevice(DateTime server) => server.subtract(_offset);

  static void sync(dynamic serverNow, {Duration rtt = Duration.zero}) {
    if (serverNow is! String) return;
    final s = DateTime.tryParse(serverNow);
    if (s == null) return;
    _offset = s.add(rtt ~/ 2).difference(DateTime.now());
    synced = true;
  }

  static Duration remaining(DateTime? endsAt) {
    if (endsAt == null) return Duration.zero;
    final d = endsAt.difference(now());
    return d.isNegative ? Duration.zero : d;
  }

  static String format(Duration d) {
    final h = d.inHours;
    final m = d.inMinutes.remainder(60).toString().padLeft(2, '0');
    final s = d.inSeconds.remainder(60).toString().padLeft(2, '0');
    return h > 0 ? '$h:$m:$s' : '$m:$s';
  }
}
