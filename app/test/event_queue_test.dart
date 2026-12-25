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
    await q.add('a', [
      {'type': 'exit_attempt', 'at': 1000, 'detail': {'kind': 'left_app'}},
      {'type': 'screen_off', 'at': 2000},
    ]);
    await q.flush('a', 't');
    expect(sent.map((e) => e['p_type']), ['exit_attempt']);
    online = true;
    await q.flush('a', 't');
    expect(sent.map((e) => e['p_type']), ['exit_attempt', 'exit_attempt', 'screen_off']);
    expect((sent[0]['p_detail'] as Map)['eid'], (sent[1]['p_detail'] as Map)['eid']);
    await q.flush('a', 't');
    expect(sent, hasLength(3));
  });

  test('an event the server refuses does not block the ones behind it', () async {
    final sent = <String>[];
    final q = EventQueue(send: (a) async {
      sent.add(a['p_type'] as String);
      if (a['p_type'] == 'old_kind') throw ApiError('NZ_BAD_EVENT');
    });
    await q.add('a', [{'type': 'old_kind', 'at': 1}, {'type': 'screen_opened', 'at': 2}]);
    await q.flush('a', 't');
    expect(sent, ['old_kind', 'screen_opened']);
  });

  test('an event added while sending is kept', () async {
    late final EventQueue q;
    final sent = <String>[];
    Future<void>? added;
    q = EventQueue(send: (a) async {
      sent.add(a['p_type'] as String);
      added ??= q.add('a', [{'type': 'second', 'at': 2}]);
    });
    await q.add('a', [{'type': 'first', 'at': 1}]);
    await q.flush('a', 't');
    await added;
    await q.flush('a', 't');
    expect(sent, ['first', 'second']);
  });

  test('events wait for the student they belong to', () async {
    final sent = <String>[];
    final q = EventQueue(send: (a) async => sent.add('${a['p_token']}:${a['p_type']}'));
    await q.add('a', [{'type': 'exit_attempt', 'at': 1}]);
    await q.add('b', [{'type': 'screen_off', 'at': 2}]);
    await q.flush('b', 'token-b');
    expect(sent, ['token-b:screen_off']);
    await q.flush('a', 'token-a');
    expect(sent, ['token-b:screen_off', 'token-a:exit_attempt']);
  });

  test('an ended sign-in keeps the events for the next one', () async {
    var valid = false;
    final sent = <Object?>[];
    final q = EventQueue(send: (a) async {
      if (!valid) throw ApiError('NZ_DEVICE_REVOKED');
      sent.add(a['p_type']);
    });
    await q.add('a', [{'type': 'exit_attempt', 'at': 1}]);
    await q.flush('a', 'old');
    valid = true;
    await q.flush('a', 'new');
    expect(sent, ['exit_attempt']);
  });

  test('each event gets a random version-4 id', () async {
    final sent = <Map<String, dynamic>>[];
    final q = EventQueue(send: (a) async => sent.add(a));
    await q.add('a', [
      {'type': 'screen_off', 'at': 1000},
      {'type': 'screen_on', 'at': 2000},
    ]);
    await q.flush('a', 't');
    final ids = [for (final e in sent) (e['p_detail'] as Map)['eid'] as String];
    final v4 = RegExp(r'^[0-9a-f]{8}-[0-9a-f]{4}-4[0-9a-f]{3}-[89ab][0-9a-f]{3}-[0-9a-f]{12}$');
    expect(ids, everyElement(matches(v4)));
    expect(ids.toSet(), hasLength(2));
  });

  test('a full queue drops screen changes before a record of leaving the exam', () async {
    final sent = <Object?>[];
    final q = EventQueue(send: (a) async => sent.add(a['p_type']));
    await q.add('a', [{'type': 'exit_attempt', 'at': 1}]);
    await q.add('a', [for (var i = 0; i < 260; i++) {'type': i.isEven ? 'screen_on' : 'screen_off', 'at': 2 + i}]);
    await q.flush('a', 't');
    expect(sent, hasLength(200));
    expect(sent.first, 'exit_attempt');
  });
}
