import 'package:flutter_test/flutter_test.dart';
import 'package:nazaha/core/proctor_controller.dart';

HallStudent _student(String id, String status, {bool violation = false, String? alert, bool excused = false, String? alertAt}) =>
    HallStudent.fromJson({
      'account_id': id, 'full_name': 'طالب $id', 'status': status, 'violation': violation,
      'open_alert': alert, 'excused': excused, 'alert_at': alertAt,
    });

void main() {
  test('an alert is undecided until somebody rules on it', () {
    expect(_student('1', 'screen_opened', alert: 'screen_opened').undecided, isTrue);
    expect(_student('2', 'violation', violation: true, alert: 'screen_opened').undecided, isFalse);
    expect(_student('3', 'asleep').undecided, isFalse);
    // After the end every status is "finished"; the alert is what still counts.
    expect(_student('4', 'finished', alert: 'exit_attempt').undecided, isTrue);
  });

  test('the alert time and earlier excuses reach the proctor', () {
    final s = _student('1', 'screen_opened', alert: 'screen_opened', excused: true, alertAt: '2026-12-27T08:15:00Z');
    expect(s.alertAt!.toUtc(), DateTime.utc(2026, 12, 27, 8, 15));
    expect(s.excused, isTrue);
    expect(_student('2', 'asleep').alertAt, isNull);
  });

  test('the header counts alerts, checks and violations apart', () {
    final c = ProctorController('s1')
      ..students = [
        _student('1', 'screen_opened', alert: 'screen_opened'),
        _student('2', 'offline'),
        _student('3', 'violation', violation: true),
        _student('4', 'phone_moved'),
        _student('5', 'unseen'),
        _student('6', 'asleep_check'),
        _student('7', 'asleep'),
        _student('8', 'locked'),
        _student('9', 'no_device', alert: 'exit_attempt'),
      ];
    expect(c.alertCount, 2, reason: 'a recorded violation was decided and no longer waits');
    expect(c.checkCount, 3);
    expect(c.violationCount, 1);
    expect(c.undecidedCount, 2, reason: 'the alert of a student turned into "no phone" stays for the record');
  });

  test('the end of the exam is announced by what happened', () {
    expect(ProctorController.endNotice(left: const Duration(minutes: 40), endedHere: true), isNull);
    expect(ProctorController.endNotice(left: const Duration(minutes: 40), endedHere: false), 'أنهى زميلك الامتحان');
    expect(ProctorController.endNotice(left: Duration.zero, endedHere: false), 'انتهى وقت الامتحان');
    expect(ProctorController.endNotice(left: const Duration(seconds: -4), endedHere: false), 'انتهى وقت الامتحان');
  });

  test('the summary reads the record code in groups of four', () {
    final s = SessionSummary.fromJson({
      'session': {'verify_code': 'A1B2C3D4E5F6'},
      'left_early': 7, 'hall_releases': 1, 'extended_min': 15, 'proctors': ['د. أحمد', 'د. سامي'],
    });
    expect(s.verifyCodeGrouped, 'A1B2-C3D4-E5F6');
    expect([s.leftEarly, s.hallReleases, s.extendedMin], [7, 1, 15]);
    expect(s.proctors, ['د. أحمد', 'د. سامي']);
  });

  test('a summary before the end has no code', () {
    final s = SessionSummary.fromJson({'session': {'verify_code': null}});
    expect(s.verifyCodeGrouped, isNull);
    expect(s.leftEarly, 0);
    expect(s.proctors, isEmpty);
  });
}
