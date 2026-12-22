import 'dart:convert';
import 'dart:math';

import 'package:shared_preferences/shared_preferences.dart';

import 'api.dart';
import 'server_clock.dart';

typedef EventSender = Future<void> Function(Map<String, dynamic> args);

/// Events waiting to reach the server, kept on disk so they survive a restart.
///
/// Each one leaves the queue only after the server has answered it, and carries an id, so sending it
/// again after a lost reply cannot store it twice or reopen an alert the proctor has settled.
class EventQueue {
  EventQueue({EventSender? send}) : _send = send ?? _sendToServer;

  static const _key = 'nz_event_queue';
  static const _max = 200;

  final EventSender _send;
  Future<void> _turn = Future.value();

  static Future<void> _sendToServer(Map<String, dynamic> args) =>
      Api.instance.rpc('nz_student_event', args, const Duration(seconds: 6));

  /// Adding and sending touch the same list, so they take turns.
  Future<void> _exclusive(Future<void> Function() work) {
    final run = _turn.then((_) => work());
    _turn = run.catchError((_) {});
    return run;
  }

  Future<void> add(List<Map<String, dynamic>> events) => _exclusive(() async {
        final p = await SharedPreferences.getInstance();
        final q = p.getStringList(_key) ?? [];
        for (final e in events) {
          final detail = Map<String, dynamic>.from(e['detail'] as Map? ?? {});
          detail['eid'] ??= _id();
          q.add(jsonEncode({...e, 'detail': detail}));
        }
        if (q.length > _max) q.removeRange(0, q.length - _max);
        await p.setStringList(_key, q);
      });

  Future<void> flush(String token) => _exclusive(() async {
        final p = await SharedPreferences.getInstance();
        final q = p.getStringList(_key) ?? [];
        while (q.isNotEmpty) {
          final e = jsonDecode(q.first) as Map<String, dynamic>;
          final at = e['at'];
          try {
            await _send({
              'p_token': token,
              'p_type': e['type'],
              'p_detail': e['detail'],
              'p_battery': e['battery'],
              'p_at': at is int
                  ? ServerClock.toServer(DateTime.fromMillisecondsSinceEpoch(at)).toUtc().toIso8601String()
                  : null,
            });
          } on ApiError catch (err) {
            if (err.network) return;
            // The server understood and refused it; sending it again cannot help.
          }
          q.removeAt(0);
          await p.setStringList(_key, q);
        }
      });

  static final _random = Random.secure();

  /// Random UUID (version 4).
  static String _id() {
    final b = List<int>.generate(16, (_) => _random.nextInt(256));
    b[6] = (b[6] & 0x0f) | 0x40;
    b[8] = (b[8] & 0x3f) | 0x80;
    final h = b.map((x) => x.toRadixString(16).padLeft(2, '0')).join();
    return '${h.substring(0, 8)}-${h.substring(8, 12)}-${h.substring(12, 16)}-${h.substring(16, 20)}-${h.substring(20)}';
  }
}
