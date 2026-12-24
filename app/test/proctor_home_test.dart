import 'package:flutter_test/flutter_test.dart';
import 'package:nazaha/ui/proctor/home_model.dart';

Map<String, dynamic> _exam(String id, DateTime start, {bool mine = false, String? session, int duration = 60}) => {
      'id': id, 'course_name': 'مادة $id', 'hall_name': 'قاعة 1', 'starts_at': start.toUtc().toIso8601String(),
      'duration_min': duration, 'mine': mine, 'session': session,
    };

void main() {
  final now = DateTime(2026, 12, 27, 10);

  ProctorHomeData home(List<Map<String, dynamic>> exams) =>
      ProctorHomeData.fromJson({'exams': exams, 'sessions': const <dynamic>[]});

  test('an exam is due from an hour before its start until its planned end', () {
    HomeExam at(Duration fromNow, {String? session}) => HomeExam.fromJson(_exam('a', now.add(fromNow), session: session));
    expect(at(const Duration(minutes: 30)).isNow(now), isTrue);
    expect(at(const Duration(minutes: -50)).isNow(now), isTrue);
    expect(at(const Duration(minutes: 61)).isNow(now), isFalse, reason: 'too early');
    expect(at(const Duration(minutes: -60)).isNow(now), isFalse, reason: 'its time is over');
    expect(at(const Duration(minutes: 10), session: 'ended').isNow(now), isFalse);
  });

  test('the exam offered first is the due one, his own before an unassigned one', () {
    final h = home([
      _exam('tomorrow', now.add(const Duration(hours: 17)), mine: true),
      _exam('unassigned', now.add(const Duration(minutes: 5))),
      _exam('mine', now.add(const Duration(minutes: 20)), mine: true),
      _exam('open', now, mine: true, session: 'preparing'),
    ]);
    expect(h.nextExam(now)!.id, 'mine');
  });

  test('nothing is offered first when no exam is due', () {
    expect(home([_exam('tomorrow', now.add(const Duration(hours: 17)), mine: true)]).nextExam(now), isNull);
    expect(home([_exam('done', now, mine: true, session: 'ended')]).nextExam(now), isNull);
  });

  test('ended sessions come from the server when it lists them', () {
    final old = ProctorHomeData.fromJson({'exams': const <dynamic>[], 'sessions': const <dynamic>[]});
    expect(old.ended, isNull, reason: 'an older server: the phone falls back to what it saw end');
    expect(old.securityTest, isFalse);

    final h = ProctorHomeData.fromJson({
      'security_test': true,
      'exams': const <dynamic>[],
      'sessions': [
        {'id': 's1', 'course_name': 'فيزياء', 'hall_name': 'قاعة 3', 'status': 'running'},
        {'id': 's2', 'course_name': '', 'hall_name': null, 'status': 'preparing'},
      ],
      'ended': [
        {'id': 's0', 'course_name': 'رياضيات', 'hall_name': null, 'open_alerts': 2,
         'decide_until': now.add(const Duration(minutes: 10)).toUtc().toIso8601String()},
      ],
    });
    expect(h.securityTest, isTrue);
    expect([h.sessions[0].title, h.sessions[0].running], ['فيزياء · قاعة 3', true]);
    expect([h.sessions[1].title, h.sessions[1].running], ['جلسة بدون اسم', false]);
    expect(h.ended!.single.title, 'رياضيات');
    expect(h.ended!.single.canDecide(now), isTrue);
    expect(h.ended!.single.canDecide(now.add(const Duration(minutes: 11))), isFalse, reason: 'the half hour is over');
  });

  test('a session with no open alert has nothing left to decide', () {
    const s = EndedSession(id: 's', title: 'x');
    expect(s.canDecide(now), isFalse);
  });
}
