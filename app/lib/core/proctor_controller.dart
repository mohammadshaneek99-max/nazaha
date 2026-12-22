import 'dart:async';

import 'package:flutter/foundation.dart';
import 'package:wakelock_plus/wakelock_plus.dart';

import 'api.dart';
import 'ble.dart';
import 'distance_calibration.dart';
import 'hall_presence.dart';
import 'lock_bridge.dart';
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
  final String? sweep;
  final bool violation;
  final String? medicalNote;
  final bool hasMedical;

  /// Signed in on another phone shortly before check-in.
  final bool newPhone;

  /// Reported enforced-locked within the last 30 s.
  final bool lockedNow;

  HallStudent.fromJson(Map<String, dynamic> j)
      : accountId = j['account_id'] as String,
        fullName = j['full_name'] as String,
        number = j['university_number'] as String?,
        seat = j['seat'] as String?,
        bleId = (j['ble_id'] as num?)?.toInt() ?? 0,
        status = j['status'] as String,
        battery = (j['battery'] as num?)?.toInt(),
        sweep = j['sweep'] as String?,
        violation = j['violation'] == true,
        medicalNote = j['medical_note'] as String?,
        hasMedical = j['has_medical'] == true || j['medical_note'] != null,
        newPhone = j['new_phone'] == true,
        lockedNow = j['locked_now'] == true;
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
    return parts.isEmpty ? 'امتحان - $durationMin دقيقة' : parts.join(' - ');
  }
}

/// Proctor-side loop: 3 s polling, session beacon, and student heartbeat capture.
class ProctorController extends ChangeNotifier {
  ProctorController(this.sessionId);
  final String sessionId;

  HallSession? session;
  List<HallStudent> students = [];
  int redCount = 0;
  bool online = true;

  /// Who is near this phone, by name, from the students' own beacons.
  final HallPresence presence = HallPresence();
  String? lastError;

  /// When the list last came from the server; an old list must not pass for a live one.
  DateTime? updatedAt;
  bool get stale => updatedAt != null && DateTime.now().difference(updatedAt!) > const Duration(seconds: 12);

  /// Set when the token is rejected; the screen returns to sign-in.
  bool authLost = false;

  /// Statuses that ring the proctor's alarm, with their notification text.
  static const _alarms = {
    'exit_attempt': 'طلع من التطبيق',
    'screen_opened': 'فتح جواله',
    'not_locked': 'خارج نزاهة',
    'offline': 'انقطع الاتصال',
    'unexpected_shutdown': 'طفّى جواله بدون إذن',
    'unlocked_boot': 'شغّل جواله بدون حجز',
    'device_detected': 'انرصد معه جهاز',
    'power_requested': 'يطلب إطفاء جواله',
  };

  /// Worth a look but no accusation: a notification without the alarm.
  static const _checks = {
    'phone_moved': 'رفع جواله عن الطاولة',
    'camera_opened': 'الكاميرا اشتغلت بجواله',
    'screen_lit': 'شاشته ضايلة مضوّية',
    'call_connected': 'في مكالمة على جواله',
    'monitor_gap': 'المراقبة انقطعت عن جواله شوي',
    'app_covered': 'في إشي غطّى نزاهة بجواله',
    'asleep_check': 'جواله ساكت من فترة',
  };

  static bool isCheck(String status) => _checks.containsKey(status);
  Set<String>? _alarmed; // null until first load: existing alerts do not ring
  final Map<String, DateTime> _lastAlarmAt = {};
  DateTime _lastRing = DateTime.fromMillisecondsSinceEpoch(0);
  bool _keepAlive = false;
  String? _remindedFor;
  String? _endedFor;

  void _checkAlarms() {
    final now = <String>{};
    final fresh = <HallStudent>[];
    final t = DateTime.now();
    for (final st in students) {
      if (!_alarms.containsKey(st.status) && !_checks.containsKey(st.status)) continue;
      final k = '${st.accountId}:${st.status}';
      now.add(k);
      if (_alarmed != null && !_alarmed!.contains(k)) {
        // Flaky connections flip statuses back and forth; ring at most every 2 min per student and status.
        final last = _lastAlarmAt[k];
        if (last == null || t.difference(last) > const Duration(minutes: 2)) {
          fresh.add(st);
          _lastAlarmAt[k] = t;
        }
      }
    }
    _alarmed = now;
    if (fresh.isEmpty) return;
    // When many phones go quiet together it is the hall's Wi-Fi, not the students.
    final quiet = fresh.where((s) => s.status == 'asleep_check').length;
    if (quiet > 3) fresh.removeWhere((s) => s.status == 'asleep_check');
    if (fresh.any((s) => _alarms.containsKey(s.status)) && t.difference(_lastRing) > const Duration(seconds: 5)) {
      _lastRing = t;
      LockBridge.instance.ring();
    }
    for (final st in fresh.take(3)) {
      LockBridge.instance.notify(
        _alarms.containsKey(st.status) ? '${st.fullName} ${_alarms[st.status]}' : 'شيّك على ${st.fullName}: ${_checks[st.status]}',
        [if (st.seat != null) 'المقعد ${st.seat}', session?.title ?? ''].where((e) => e.isNotEmpty).join(' · '),
      );
    }
    if (fresh.length > 3) {
      LockBridge.instance.notify('و${fresh.length - 3} طلاب كمان عندهم تنبيه', 'افتح نزاهة وشوف القائمة');
    }
  }

  /// Five-minute and time-up reminders: notification only, no alarm.
  void _checkTime() {
    final s = session;
    if (s == null || s.status != 'running' || s.endsAt == null) return;
    final left = s.endsAt!.difference(ServerClock.now());
    if (left <= const Duration(minutes: 5) && left > const Duration(minutes: 4) && _remindedFor != s.id) {
      _remindedFor = s.id;
      LockBridge.instance.notify('باقي 5 دقايق على نهاية الامتحان', s.title);
    }
    if (left <= Duration.zero && _endedFor != s.id) {
      _endedFor = s.id;
      LockBridge.instance.notify('انتهى وقت الامتحان', '${s.title} · جوالات الطلاب بتنفتح لحالها');
    }
  }

  Timer? _poll;
  Timer? _bleFlush;
  final Map<int, Map<String, int>> _seen = {}; // bleId -> {battery, flags}
  bool _busy = false;

  String get _token => SessionStore.instance.current!.token;

  void start() {
    unawaited(DistanceCalibration.load());
    WakelockPlus.enable();
    refresh();
    _poll = Timer.periodic(const Duration(seconds: 3), (_) => refresh());
    _bleFlush = Timer.periodic(const Duration(seconds: 6), (_) => _flushBle());
    resumeBeaconScan();
  }

  /// The sweep screen pauses this and restarts it when it closes.
  void resumeBeaconScan() {
    BleService.instance.startScan(onBeacon: handleBeacon);
  }

  /// The device detector forwards beacons here so heartbeats keep flowing while it is open.
  void handleBeacon(NzBeacon b) {
    if (b.kind == 1 && session != null && b.code == session!.bleCode && b.bleId > 0) {
      _seen[b.bleId] = {'bat': b.battery, 'f': b.flags};
      presence.feed(b.bleId, b.rssi);
    }
  }

  @override
  void dispose() {
    _poll?.cancel();
    _bleFlush?.cancel();
    BleService.instance.stopScan();
    BleService.instance.stopAdvertising();
    if (_keepAlive) LockBridge.instance.keepAlive(false);
    WakelockPlus.disable();
    super.dispose();
  }

  Future<void> refresh() async {
    if (_busy) return;
    _busy = true;
    try {
      final t0 = DateTime.now();
      final r = Map<String, dynamic>.from(await Api.instance.rpc('nz_session_state', {
        'p_token': _token,
        'p_session_id': sessionId,
      }) as Map);
      ServerClock.sync(r['server_now'], rtt: DateTime.now().difference(t0));
      session = HallSession.fromJson(Map<String, dynamic>.from(r['session'] as Map));
      students = (r['students'] as List).map((e) => HallStudent.fromJson(Map<String, dynamic>.from(e as Map))).toList();
      redCount = ((r['counts'] as Map)['red'] as num).toInt();
      online = true;
      updatedAt = DateTime.now();
      lastError = null;
      final running = session?.status == 'running';
      if (running != _keepAlive) {
        _keepAlive = running;
        unawaited(LockBridge.instance.keepAlive(running));
      }
      if (session?.status != 'ended') _checkAlarms();
      _checkTime();
      await _advertise();
    } on ApiError catch (e) {
      online = !e.network;
      lastError = e.message;
      if (e.isAuth) authLost = true;
      // Offline: keep advertising the last known state so student phones stay locked.
      await _advertise();
    } finally {
      _busy = false;
      notifyListeners();
    }
  }

  Future<void> _advertise() async {
    final s = session;
    if (s == null) return;
    final st = switch (s.status) { 'preparing' => 1, 'running' => 2, _ => 3 };
    await BleService.instance.advertiseProctor(code: s.bleCode, status: st, endsAt: s.endsAt);
  }

  Future<void> _flushBle() async {
    if (_seen.isEmpty || session == null) return;
    final items = _seen.entries.map((e) => {'b': e.key, 'bat': e.value['bat'], 'f': e.value['f']}).toList();
    _seen.clear();
    try {
      await Api.instance.rpc('nz_ble_seen', {'p_token': _token, 'p_session_id': sessionId, 'p_items': items});
    } catch (_) {}
  }

  Future<Map<String, dynamic>> checkin(String qr) async {
    final r = await Api.instance.rpc('nz_checkin', {'p_token': _token, 'p_session_id': sessionId, 'p_qr': qr, 'p_seat': null});
    unawaited(refresh());
    return Map<String, dynamic>.from(r as Map);
  }

  Future<Map<String, dynamic>> checkinManual(String number, String code) async {
    final r = await Api.instance.rpc('nz_checkin_manual', {
      'p_token': _token, 'p_session_id': sessionId, 'p_number': number, 'p_code': code, 'p_seat': null,
    });
    unawaited(refresh());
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
    await refresh();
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
    unawaited(refresh());
  }

  Future<void> startExam() async {
    await Api.instance.rpc('nz_session_start', {'p_token': _token, 'p_session_id': sessionId});
    await refresh();
  }

  Future<void> extend(int minutes) async {
    await Api.instance.rpc('nz_session_extend', {'p_token': _token, 'p_session_id': sessionId, 'p_minutes': minutes});
    await refresh();
  }

  Future<void> endExam() async {
    await Api.instance.rpc('nz_session_end', {'p_token': _token, 'p_session_id': sessionId});
    await refresh();
  }

  Future<void> decide(String accountId, String decision) async {
    await Api.instance.rpc('nz_decide', {
      'p_token': _token, 'p_session_id': sessionId, 'p_account_id': accountId, 'p_decision': decision,
    });
    await refresh();
  }
}
