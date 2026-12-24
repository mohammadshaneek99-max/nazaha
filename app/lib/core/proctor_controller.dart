import 'dart:async';

import 'package:flutter/foundation.dart';
import 'package:wakelock_plus/wakelock_plus.dart';

import '../l10n/l10n.dart';
import 'api.dart';
import 'ble.dart';
import 'distance_calibration.dart';
import 'hall_presence.dart';
import 'lock_bridge.dart';
import 'push.dart';
import 'server_clock.dart';
import 'session_store.dart';

class HallStudent {
  final String accountId;
  final String fullName;
  final String? number;
  final String? seat;
  final int bleId;
  final String status;
  final int? battery;
  final bool violation;

  /// The alert nobody has decided on. After the end [status] is `finished` for everyone.
  final String? openAlert;
  final bool hasMedical;

  /// Signed in on another phone shortly before check-in.
  final bool newPhone;

  /// Reported enforced-locked within the last 30 s.
  final bool lockedNow;

  /// When the open alert was raised, and whether an earlier one was already excused.
  final DateTime? alertAt;
  final bool excused;

  HallStudent.fromJson(Map<String, dynamic> j)
      : accountId = j['account_id'] as String,
        fullName = j['full_name'] as String,
        number = j['university_number'] as String?,
        seat = j['seat'] as String?,
        bleId = (j['ble_id'] as num?)?.toInt() ?? 0,
        status = j['status'] as String,
        battery = (j['battery'] as num?)?.toInt(),
        violation = j['violation'] == true,
        openAlert = j['open_alert'] as String?,
        hasMedical = j['has_medical'] == true,
        newPhone = j['new_phone'] == true,
        lockedNow = j['locked_now'] == true,
        alertAt = j['alert_at'] == null ? null : DateTime.parse(j['alert_at'] as String).toLocal(),
        excused = j['excused'] == true;

  /// An alert nobody has ruled on; a recorded violation is a ruling.
  bool get undecided => openAlert != null && !violation;
}

class HallSession {
  final String id;
  final String status;
  final String? courseName;
  final String? hallName;
  final int durationMin;
  final DateTime? endsAt;
  final String joinCode;
  final int bleCode;

  HallSession.fromJson(Map<String, dynamic> j)
      : id = j['id'] as String,
        status = j['status'] as String,
        courseName = j['course_name'] as String?,
        hallName = j['hall_name'] as String?,
        durationMin = (j['duration_min'] as num).toInt(),
        endsAt = j['ends_at'] == null ? null : DateTime.parse(j['ends_at'] as String).toLocal(),
        joinCode = j['join_code'] as String,
        bleCode = (j['ble_code'] as num).toInt();

  String get title {
    final parts = [courseName, hallName].whereType<String>().where((e) => e.isNotEmpty).toList();
    return parts.isEmpty ? tr.sessionUntitled(durationMin) : parts.join(' - ');
  }
}

/// The record's numbers after the end, as the proctor takes them away.
class SessionSummary {
  final String? verifyCode;
  final int leftEarly;
  final int hallReleases;
  final int extendedMin;
  final List<String> proctors;

  SessionSummary.fromJson(Map<String, dynamic> j)
      : verifyCode = (j['session'] as Map?)?['verify_code'] as String?,
        leftEarly = (j['left_early'] as num?)?.toInt() ?? 0,
        hallReleases = (j['hall_releases'] as num?)?.toInt() ?? 0,
        extendedMin = (j['extended_min'] as num?)?.toInt() ?? 0,
        proctors = [for (final p in (j['proctors'] as List?) ?? const []) p as String];

  /// Twelve characters in groups of four, as printed on the record.
  String? get verifyCodeGrouped => verifyCode?.replaceAllMapped(RegExp('.{4}(?=.)'), (m) => '${m[0]}-');
}

/// Proctor-side loop: 3 s polling, session beacon, and student heartbeat capture.
class ProctorController extends ChangeNotifier {
  ProctorController(this.sessionId);
  final String sessionId;

  HallSession? session;
  List<HallStudent> students = [];
  int redCount = 0;
  bool online = true;

  /// Security test mode is on for this university: a phone that goes silent keeps looking normal.
  bool securityTest = false;

  /// The server knows the hall release. Older servers do not send the security test flag either.
  bool canReleaseHall = false;

  /// Alerts waiting for the proctor. A recorded violation is red too, but it was decided.
  int get alertCount => students.where((s) => s.status != 'violation' && _alarms.contains(s.status)).length;

  /// Students worth a walk past: no accusation, no alarm.
  int get checkCount => students.where((s) => isCheck(s.status) || s.status == 'unseen').length;
  int get violationCount => students.where((s) => s.violation).length;
  int get undecidedCount => students.where((s) => s.undecided).length;

  /// Who is near this phone, from the students' own beacons.
  final HallPresence presence = HallPresence();
  String? lastError;

  /// When the list last came from the server; an old list must not pass for a live one.
  DateTime? updatedAt;
  bool get stale => updatedAt != null && DateTime.now().difference(updatedAt!) > const Duration(seconds: 12);

  /// Set when the token is rejected; the screen returns to sign-in.
  bool authLost = false;

  /// Statuses that ring the proctor's alarm.
  static const _alarms = {
    'exit_attempt', 'screen_opened', 'not_locked', 'offline', 'unexpected_shutdown', 'unlocked_boot',
    'device_detected', 'power_requested',
  };

  /// Worth a look but no accusation: a notification without the alarm.
  static const _checks = {
    'phone_moved', 'camera_opened', 'screen_lit', 'call_connected', 'monitor_gap', 'app_covered',
    'asleep_check',
  };

  /// What a notification says about a student in [status].
  static String _alertText(String status) => switch (status) {
        'exit_attempt' => tr.alertExitAttempt,
        'screen_opened' => tr.alertScreenOpened,
        'not_locked' => tr.alertNotLocked,
        'offline' => tr.alertOffline,
        'unexpected_shutdown' => tr.alertUnexpectedShutdown,
        'unlocked_boot' => tr.alertUnlockedBoot,
        'device_detected' => tr.alertDeviceDetected,
        'power_requested' => tr.alertPowerRequested,
        'phone_moved' => tr.alertPhoneMoved,
        'camera_opened' => tr.alertCameraOpened,
        'screen_lit' => tr.alertScreenLit,
        'call_connected' => tr.alertCallConnected,
        'monitor_gap' => tr.alertMonitorGap,
        'app_covered' => tr.alertAppCovered,
        'asleep_check' => tr.alertAsleepCheck,
        _ => '',
      };

  /// These flip back and forth on a bad connection or at the student's will: announced at most every 2 min.
  static const _flips = {'offline', 'not_locked', 'asleep_check', 'power_requested'};

  static bool isCheck(String status) => _checks.contains(status);

  Set<String>? _alarmed; // null until first load: existing alerts do not ring
  final Map<String, DateTime> _lastAlarmAt = {}; // by "account:status"
  DateTime _lastRing = DateTime.fromMillisecondsSinceEpoch(0);
  DateTime _lastNetworkNotice = DateTime.fromMillisecondsSinceEpoch(0);
  bool _linked = false;
  DateTime? _listTime; // server time of the list in [students]
  DateTime? _remindedFor; // end times, so an extension is announced again
  DateTime? _endedFor;
  bool _endedHere = false; // this phone pressed "end"

  void _checkAlarms() {
    final now = <String>{};
    final fresh = <HallStudent>[];
    final t = DateTime.now();
    final recent = <String, int>{}; // status -> students announced in the last 15 s
    for (final st in students) {
      if (!_alarms.contains(st.status) && !_checks.contains(st.status)) continue;
      final k = '${st.accountId}:${st.status}';
      final last = _lastAlarmAt[k];
      if (_alarmed != null && !_alarmed!.contains(k)) {
        // Left out of [now], so it is announced later if it lasts.
        if (last != null && _flips.contains(st.status) && t.difference(last) < const Duration(minutes: 2)) continue;
        fresh.add(st);
        _lastAlarmAt[k] = t;
      }
      now.add(k);
      final at = _lastAlarmAt[k];
      if (at != null && t.difference(at) < const Duration(seconds: 15)) recent[st.status] = (recent[st.status] ?? 0) + 1;
    }
    _alarmed = now;
    if (fresh.isEmpty) return;

    // Many phones going quiet together is the hall's network, not the students.
    if ((recent['asleep_check'] ?? 0) > 3) fresh.removeWhere((s) => s.status == 'asleep_check');
    var networkDown = false;
    if ((recent['offline'] ?? 0) > 3) {
      fresh.removeWhere((s) => s.status == 'offline');
      networkDown = t.difference(_lastNetworkNotice) > const Duration(minutes: 1);
    }
    if (networkDown) {
      _lastNetworkNotice = t;
      LockBridge.instance.notify(tr.notifyNetworkDownTitle, tr.notifyNetworkDownBody);
    }
    // Before the start students still handle their phones; the list shows it, the alarm waits.
    final ring = session?.status == 'running' && (networkDown || fresh.any((s) => _alarms.contains(s.status)));
    if (ring && t.difference(_lastRing) > const Duration(seconds: 5)) {
      _lastRing = t;
      // A lost connection alone gets its own pattern; with a student's alert the alert wins.
      final onlyNetwork = networkDown && !fresh.any((s) => _alarms.contains(s.status) && s.status != 'offline');
      LockBridge.instance.ring(quiet: SessionStore.instance.quietAlerts, network: onlyNetwork);
    }
    for (final st in fresh.take(3)) {
      LockBridge.instance.notify(
        _alarms.contains(st.status) ? tr.notifyAlarm(st.fullName, _alertText(st.status)) : tr.notifyCheck(st.fullName, _alertText(st.status)),
        [if (st.seat != null) tr.seatNumber(st.seat!), session?.title ?? ''].where((e) => e.isNotEmpty).join(' · '),
        id: Push.alertId(sessionId, st.accountId),
        session: sessionId,
      );
    }
    final listTime = _listTime;
    if (listTime != null && fresh.any((s) => s.openAlert != null)) unawaited(Push.instance.seen(listTime));
    if (fresh.length > 3) {
      LockBridge.instance.notify(tr.notifyMoreAlerts(fresh.length - 3), tr.notifyOpenList);
    }
  }

  /// How the end of a running exam is announced on this phone, or null when it ended here.
  /// [left] is the time that remained on the clock known before the end arrived.
  static String? endNotice({required Duration left, required bool endedHere}) {
    if (endedHere) return null;
    return left > const Duration(seconds: 30) ? tr.notifyColleagueEnded : tr.notifyTimeUp;
  }

  /// Five-minute and time-up reminders: notification only, no alarm. Time-up arrives as "ended", and
  /// ending by hand moves the end time, so the session known [before] the poll decides.
  void _checkTime(HallSession? before) {
    final s = session;
    if (s == null || before == null || before.status != 'running') return;
    final end = s.status == 'running' ? s.endsAt : before.endsAt;
    if (end == null) return;
    final left = end.difference(ServerClock.now());
    if (s.status == 'ended' && _endedFor != end) {
      _endedFor = end;
      final title = endNotice(left: left, endedHere: _endedHere);
      if (title != null) LockBridge.instance.notify(title, tr.notifyPhonesUnlock(s.title));
      return;
    }
    if (left <= const Duration(minutes: 5) && left > const Duration(minutes: 4) && _remindedFor != end) {
      _remindedFor = end;
      LockBridge.instance.notify(tr.notifyFiveMinutes, tr.notifyExtendNow(s.title));
    }
    // Without a connection the end never arrives from the server; the clock still says so.
    if (left <= Duration.zero && _endedFor != end) {
      _endedFor = end;
      LockBridge.instance.notify(tr.notifyTimeUp, tr.notifyPhonesUnlock(s.title));
    }
  }

  Timer? _poll;
  Timer? _bleFlush;
  final Map<int, Map<String, int>> _seen = {}; // bleId -> {battery, flags}
  Future<void>? _inFlight;
  bool _broadcasting = false;
  bool _disposed = false;

  String get _token => SessionStore.instance.current!.token;

  void start() {
    unawaited(DistanceCalibration.load());
    WakelockPlus.enable();
    refresh();
    _poll = Timer.periodic(const Duration(seconds: 3), (_) => refresh());
    _bleFlush = Timer.periodic(const Duration(seconds: 6), (_) => _flushBle());
    resumeBeaconScan();
  }

  /// The sweep and detector screens take over the scan and call this when they close.
  void resumeBeaconScan() {
    // Signing out can dispose this controller before the screen on top of it.
    if (!_disposed) BleService.instance.startScan(onBeacon: handleBeacon);
  }

  void handleBeacon(NzBeacon b) {
    if (b.kind == 1 && session != null && b.code == session!.bleCode && b.bleId > 0) {
      _seen[b.bleId] = {'bat': b.battery, 'f': b.flags};
      presence.feed(b.bleId, b.rssi);
    }
  }

  @override
  void dispose() {
    _disposed = true;
    _poll?.cancel();
    _bleFlush?.cancel();
    BleService.instance.stopScan();
    BleService.instance.stopAdvertising();
    if (_linked) LockBridge.instance.proctorLink(false);
    WakelockPlus.disable();
    super.dispose();
  }

  Future<void> refresh() {
    if (_disposed || authLost) return Future.value();
    return _inFlight ??= _load().whenComplete(() => _inFlight = null);
  }

  /// After a change: a poll already under way may still carry the old state.
  Future<void> _reload() async {
    await _inFlight;
    await refresh();
  }

  Future<void> _load() async {
    final before = session;
    try {
      final t0 = DateTime.now();
      final r = Map<String, dynamic>.from(await Api.instance.rpc('nz_session_state', {
        'p_token': _token,
        'p_session_id': sessionId,
      }) as Map);
      if (_disposed) return;
      ServerClock.sync(r['server_now'], rtt: DateTime.now().difference(t0));
      _listTime = DateTime.tryParse('${r['server_now']}');
      session = HallSession.fromJson(Map<String, dynamic>.from(r['session'] as Map));
      students = (r['students'] as List).map((e) => HallStudent.fromJson(Map<String, dynamic>.from(e as Map))).toList();
      redCount = ((r['counts'] as Map)['red'] as num).toInt();
      securityTest = r['security_test'] == true;
      canReleaseHall = r.containsKey('security_test');
      online = true;
      updatedAt = DateTime.now();
      lastError = null;
      // From check-in, not from the start: students wait at their desks with the screen off.
      final live = session!.status != 'ended';
      if (live != _linked) {
        _linked = live;
        unawaited(LockBridge.instance.proctorLink(live, code: session!.bleCode, session: sessionId));
        if (live) unawaited(Push.instance.register());
      }
      if (session!.status != 'ended') _checkAlarms();
    } on ApiError catch (e) {
      if (_disposed) return;
      online = !e.network;
      lastError = e.message;
      if (e.isAuth) authLost = true;
    }
    _checkTime(before);
    // Offline too: the last known state keeps student phones locked. Not awaited, because the start
    // can wait on a system prompt and the alarms must keep running.
    unawaited(_advertise());
    notifyListeners();
  }

  Future<void> _advertise() async {
    final s = session;
    if (s == null || _broadcasting) return;
    _broadcasting = true;
    final st = switch (s.status) { 'preparing' => 1, 'running' => 2, _ => 3 };
    await BleService.instance.advertiseProctor(code: s.bleCode, status: st, endsAt: s.endsAt);
    _broadcasting = false;
    if (_disposed) await BleService.instance.stopAdvertising(); // left while it was starting
  }

  Future<void> _flushBle() async {
    final s = session;
    if (s == null) return;
    for (final m in await LockBridge.instance.linkStates()) {
      final b = NzBeacon.fromLink(m, code: s.bleCode);
      if (b != null) handleBeacon(b);
    }
    if (_seen.isEmpty) return;
    final items = _seen.entries.map((e) => {'b': e.key, 'bat': e.value['bat'], 'f': e.value['f']}).toList();
    _seen.clear();
    try {
      await Api.instance.rpc('nz_ble_seen', {'p_token': _token, 'p_session_id': sessionId, 'p_items': items});
    } catch (_) {
      // Not retried: the phones are heard again within seconds and fill the next batch.
    }
  }

  Future<Map<String, dynamic>> checkin(String qr) async {
    final r = await Api.instance.rpc('nz_checkin', {'p_token': _token, 'p_session_id': sessionId, 'p_qr': qr, 'p_seat': null});
    unawaited(_reload());
    return Map<String, dynamic>.from(r as Map);
  }

  Future<Map<String, dynamic>> checkinManual(String number, String code) async {
    final r = await Api.instance.rpc('nz_checkin_manual', {
      'p_token': _token, 'p_session_id': sessionId, 'p_number': number, 'p_code': code, 'p_seat': null,
    });
    unawaited(_reload());
    return Map<String, dynamic>.from(r as Map);
  }

  /// Name behind a student number, shown before anything is recorded.
  Future<Map<String, dynamic>> findStudent(String number) async {
    final r = await Api.instance.rpc('nz_find_student', {
      'p_token': _token, 'p_session_id': sessionId, 'p_number': number,
    });
    return Map<String, dynamic>.from(r as Map);
  }

  Future<void> markNoDevice(String number, String reason) async {
    await Api.instance.rpc('nz_mark_no_device', {
      'p_token': _token, 'p_session_id': sessionId, 'p_number': number, 'p_seat': null, 'p_reason': reason,
    });
    await _reload();
  }

  Future<void> setSeat(String accountId, String seat) => Api.instance.rpc('nz_set_seat', {
        'p_token': _token, 'p_session_id': sessionId, 'p_account_id': accountId, 'p_seat': seat,
      });

  /// [result] is one of: clear, detected, skipped.
  Future<void> sweep(String accountId, String result, Map<String, dynamic> detail) async {
    await Api.instance.rpc('nz_sweep', {
      'p_token': _token, 'p_session_id': sessionId, 'p_account_id': accountId,
      'p_result': result, 'p_detail': detail,
    });
    unawaited(_reload());
  }

  Future<void> startExam() async {
    await Api.instance.rpc('nz_session_start', {'p_token': _token, 'p_session_id': sessionId});
    await _reload();
  }

  Future<void> extend(int minutes) async {
    await Api.instance.rpc('nz_session_extend', {'p_token': _token, 'p_session_id': sessionId, 'p_minutes': minutes});
    await _reload();
  }

  Future<void> endExam() async {
    _endedHere = true;
    try {
      await Api.instance.rpc('nz_session_end', {'p_token': _token, 'p_session_id': sessionId});
    } catch (_) {
      _endedHere = false;
      rethrow;
    }
    await _reload();
  }

  /// [note] is what the proctor saw; it goes on the record with the decision.
  Future<void> decide(String accountId, String decision, {String? note}) async {
    await Api.instance.rpc('nz_decide', {
      'p_token': _token, 'p_session_id': sessionId, 'p_account_id': accountId, 'p_decision': decision,
      if (note != null && note.isNotEmpty) 'p_note': note,
    });
    await _reload();
  }

  /// Emergency: lets every phone go while the session stays open. Returns how many were released.
  Future<int> releaseHall(String reason) async {
    final r = await Api.instance.rpc('nz_session_release_all', {
      'p_token': _token, 'p_session_id': sessionId, 'p_reason': reason,
    });
    await _reload();
    return ((r as Map)['released'] as num).toInt();
  }

  Future<SessionSummary> summary() async {
    final r = await Api.instance.rpc('nz_session_summary', {'p_token': _token, 'p_session_id': sessionId});
    return SessionSummary.fromJson(Map<String, dynamic>.from(r as Map));
  }
}
