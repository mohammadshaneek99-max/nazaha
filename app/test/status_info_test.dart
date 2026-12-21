import 'package:flutter_test/flutter_test.dart';
import 'package:nazaha/ui/status_info.dart';
import 'package:nazaha/ui/theme.dart';

void main() {
  // Statuses the server can return; each must have a deliberate label.
  const serverStatuses = [
    'ready', 'asleep', 'locked', 'asleep_check', 'unseen', 'power_requested',
    'violation', 'screen_opened', 'exit_attempt', 'not_locked', 'offline',
    'unlocked_boot', 'device_detected', 'unexpected_shutdown',
    'powered_off', 'exempt', 'battery_dead', 'no_device', 'finished',
  ];

  test('every server status has its own label', () {
    for (final s in serverStatuses) {
      expect(StatusInfo.of(s).label, isNot(s), reason: s);
    }
  });

  test('only cheating signals ring the alarm', () {
    const alarming = {
      'violation', 'screen_opened', 'exit_attempt', 'not_locked', 'offline',
      'unlocked_boot', 'device_detected', 'unexpected_shutdown',
    };
    for (final s in serverStatuses) {
      expect(StatusInfo.of(s).red, alarming.contains(s), reason: s);
    }
  });

  test('an exempt owner is neutral, not an alert', () {
    final info = StatusInfo.of('exempt');
    expect(info.red, isFalse);
    expect(info.color, Nz.gray);
  });

  test('unknown statuses fall back to grey without crashing', () {
    final info = StatusInfo.of('something_new');
    expect(info.label, 'something_new');
    expect(info.red, isFalse);
  });
}
