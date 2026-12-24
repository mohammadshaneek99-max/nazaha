/// What `nz_proctor_home` returns, in the shape the home screen needs.
library;

import '../../l10n/l10n.dart';

String _title(Map<String, dynamic> j, String fallback) {
  final parts = [j['course_name'], j['hall_name']].whereType<String>().where((e) => e.trim().isNotEmpty).toList();
  return parts.isEmpty ? fallback : parts.join(' · ');
}

DateTime? _time(Object? v) => v is String ? DateTime.tryParse(v)?.toLocal() : null;

/// An exam on the schedule.
class HomeExam {
  final String id;
  final String title;
  final String? hallName;
  final DateTime? startsAt;
  final int durationMin;
  final bool mine;

  /// The hall opened for this exam, if any: `preparing`, `running` or `ended`.
  final String? session;

  HomeExam.fromJson(Map<String, dynamic> j)
      : id = j['id'] as String,
        title = (j['course_name'] as String?)?.trim().isNotEmpty == true ? j['course_name'] as String : tr.examUntitled,
        hallName = j['hall_name'] as String?,
        startsAt = _time(j['starts_at']),
        durationMin = (j['duration_min'] as num?)?.toInt() ?? 60,
        mine = j['mine'] == true,
        session = j['session'] as String?;

  /// From an hour before the start until the planned end: the exam a proctor at the door means.
  bool isNow(DateTime now) {
    final start = startsAt;
    if (start == null || session == 'ended') return false;
    return !now.isBefore(start.subtract(const Duration(hours: 1))) && now.isBefore(start.add(Duration(minutes: durationMin)));
  }
}

/// A hall this proctor is in that has not ended.
class HomeSession {
  final String id;
  final String title;
  final bool running;

  HomeSession.fromJson(Map<String, dynamic> j)
      : id = j['id'] as String,
        title = _title(j, tr.sessionNoName),
        running = j['status'] == 'running';
}

/// A hall of his that ended today: its summary, and its open alerts while they can be decided.
class EndedSession {
  final String id;
  final String title;
  final int openAlerts;
  final DateTime? decideUntil;

  const EndedSession({required this.id, required this.title, this.openAlerts = 0, this.decideUntil});

  EndedSession.fromJson(Map<String, dynamic> j)
      : id = j['id'] as String,
        title = _title(j, tr.sessionNoName),
        openAlerts = (j['open_alerts'] as num?)?.toInt() ?? 0,
        decideUntil = _time(j['decide_until']);

  bool canDecide(DateTime now) => openAlerts > 0 && decideUntil != null && now.isBefore(decideUntil!);
}

class ProctorHomeData {
  final List<HomeExam> exams;
  final List<HomeSession> sessions;

  /// Null from a server that does not list ended sessions yet.
  final List<EndedSession>? ended;
  final bool securityTest;

  const ProctorHomeData({this.exams = const [], this.sessions = const [], this.ended, this.securityTest = false});

  ProctorHomeData.fromJson(Map<String, dynamic> j)
      : exams = [for (final e in j['exams'] as List) HomeExam.fromJson(Map<String, dynamic>.from(e as Map))],
        sessions = [for (final s in j['sessions'] as List) HomeSession.fromJson(Map<String, dynamic>.from(s as Map))],
        ended = j['ended'] is List
            ? [for (final s in j['ended'] as List) EndedSession.fromJson(Map<String, dynamic>.from(s as Map))]
            : null,
        securityTest = j['security_test'] == true;

  /// The exam to offer first when no hall is open: happening now, his own before an unassigned one,
  /// then the nearest start.
  HomeExam? nextExam(DateTime now) {
    final current = exams.where((e) => e.session == null && e.isNow(now)).toList()
      ..sort((a, b) {
        if (a.mine != b.mine) return a.mine ? -1 : 1;
        return a.startsAt!.difference(now).abs().compareTo(b.startsAt!.difference(now).abs());
      });
    return current.firstOrNull;
  }
}
