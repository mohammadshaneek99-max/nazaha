import 'dart:convert';
import 'dart:math';

import 'package:shared_preferences/shared_preferences.dart';

import 'api.dart';
import 'server_clock.dart';
import 'uuid.dart';

typedef EventSender = Future<void> Function(Map<String, dynamic> args);

/// Events waiting to reach the server, kept on disk so they survive a restart.
///
/// Each carries an id, so sending it again after a lost reply cannot store it twice, and its owner,
/// so it is never reported under the next student who signs in on this phone.
class EventQueue {
  EventQueue({EventSender? send}) : _send = send ?? _sendToServer;
  static final EventQueue instance = EventQueue();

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

  Future<void> add(String account, List<Map<String, dynamic>> events) => _exclusive(() async {
        if (events.isEmpty) return;
        final p = await SharedPreferences.getInstance();
        final q = p.getStringList(_key) ?? [];
        for (final e in events) {
          final detail = Map<String, dynamic>.from(e['detail'] as Map? ?? {});
          detail['eid'] ??= _id();
          q.add(jsonEncode({...e, 'detail': detail, 'account': account}));
        }
        while (q.length > _max) {
          q.removeAt(_expendable(q));
        }
        await p.setStringList(_key, q);
      });

  Future<void> flush(String account, String token) => _exclusive(() async {
        final p = await SharedPreferences.getInstance();
        final q = p.getStringList(_key) ?? [];
        var i = 0;
        while (i < q.length) {
          final e = jsonDecode(q[i]) as Map<String, dynamic>;
          // Entries saved before the owner was recorded go out with the current student.
          if ((e['account'] ?? account) != account) {
            i++;
            continue;
          }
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
            // After an ended sign-in the events wait for the student's next one. Any other refusal is final.
            if (err.network || err.isAuth) return;
          }
          q.removeAt(i);
          await p.setStringList(_key, q);
        }
      });

  /// The screen going on and off fills the queue; a record of leaving the exam must outlive it.
  static int _expendable(List<String> q) {
    final i = q.indexWhere((e) => const {'screen_on', 'screen_off'}.contains((jsonDecode(e) as Map)['type']));
    return i < 0 ? 0 : i;
  }

  static final _random = Random.secure();

  /// Random UUID (version 4).
  static String _id() {
    final b = List<int>.generate(16, (_) => _random.nextInt(256));
    b[6] = (b[6] & 0x0f) | 0x40;
    b[8] = (b[8] & 0x3f) | 0x80;
    return uuidText(b);
  }
}
