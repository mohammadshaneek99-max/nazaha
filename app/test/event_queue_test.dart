import 'package:flutter_test/flutter_test.dart';
import 'package:nazaha/core/api.dart';
import 'package:nazaha/core/event_queue.dart';
import 'package:shared_preferences/shared_preferences.dart';

void main() {
  setUp(() => SharedPreferences.setMockInitialValues({}));

  test('an unreachable server loses nothing, and the retry carries the same id', () async {
    var online = false;
    final sent = <Map<String, dynamic>>[];
    final q = EventQueue(send: (a) async {
      sent.add(a);
      if (!online) throw ApiError('NZ_NETWORK', network: true);
    });
    await q.add([
      {'type': 'exit_attempt', 'at': 1000, 'detail': {'kind': 'left_app'}},
      {'type': 'screen_off', 'at': 2000},
    ]);
    await q.flush('t');
    expect(sent.map((e) => e['p_type']), ['exit_attempt']);
    online = true;
    await q.flush('t');
    expect(sent.map((e) => e['p_type']), ['exit_attempt', 'exit_attempt', 'screen_off']);
    expect((sent[0]['p_detail'] as Map)['eid'], (sent[1]['p_detail'] as Map)['eid']);
    await q.flush('t');
    expect(sent, hasLength(3));
  });

  test('an event the server refuses does not block the ones behind it', () async {
    final sent = <String>[];
    final q = EventQueue(send: (a) async {
      sent.add(a['p_type'] as String);
      if (a['p_type'] == 'old_kind') throw ApiError('NZ_BAD_EVENT');
    });
    await q.add([{'type': 'old_kind', 'at': 1}, {'type': 'screen_opened', 'at': 2}]);
    await q.flush('t');
    expect(sent, ['old_kind', 'screen_opened']);
  });

  test('an event added while sending is kept', () async {
    late final EventQueue q;
    final sent = <String>[];
    Future<void>? added;
    q = EventQueue(send: (a) async {
      sent.add(a['p_type'] as String);
      added ??= q.add([{'type': 'second', 'at': 2}]);
    });
    await q.add([{'type': 'first', 'at': 1}]);
    await q.flush('t');
    await added;
    await q.flush('t');
    expect(sent, ['first', 'second']);
  });
}
