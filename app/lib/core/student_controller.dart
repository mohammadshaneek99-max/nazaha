import 'dart:async';
import 'dart:convert';
import 'dart:io';

import 'package:battery_plus/battery_plus.dart';
import 'package:flutter/foundation.dart';
import 'package:shared_preferences/shared_preferences.dart';

import 'api.dart';
import 'ble.dart';
import 'lock_bridge.dart';
import 'server_clock.dart';
import 'session_store.dart';

enum StudentPhase { idle, checkedIn, locked, ended }

class StudentSession {
  final String id;
  final String status; // preparing | running | ended
  final String? courseName;
  final String? hallName;
  final DateTime? endsAt;
  final int bleCode;
  final String? seat;
  final int bleId;
  final String myState;
  final String myStatus;
  final bool relock;
  final bool powerApproved;
  final int durationMin;

  StudentSession.fromJson(Map<String, dynamic> s, Map<String, dynamic> me)
      : id = s['id'] as String,
        status = s['status'] as String,
        courseName = s['course_name'] as String?,
        hallName = s['hall_name'] as String?,
        endsAt = s['ends_at'] == null ? null : DateTime.parse(s['ends_at'] as String).toLocal(),
        bleCode = (s['ble_code'] as num?)?.toInt() ?? 0,
        seat = me['seat'] as String?,
        bleId = (me['ble_id'] as num?)?.toInt() ?? 0,
        myState = me['state'] as String? ?? 'checked_in',
        myStatus = me['status'] as String? ?? '',
        relock = me['relock'] == true,
        powerApproved = me['power_approved'] == true,
        durationMin = (s['duration_min'] as num?)?.toInt() ?? 0;

  String get title => [courseName, hallName].whereType<String>().where((e) => e.isNotEmpty).join(' - ');
}

/// عقل تطبيق الطالب: نبض، قرار القفل، أحداث، ووضع عدم الاتصال بالبلوتوث.
class StudentController extends ChangeNotifier {
  StudentController({required this.onSignedOut});
  final VoidCallback onSignedOut;

  final _battery = Battery();
  Timer? _timer;
  bool _tickBusy = false;
  int _netFailures = 0;
  bool _bleScanning = false;

  StudentPhase phase = StudentPhase.idle;
  StudentSession? session;
  NativeLockState native = const NativeLockState(locked: false);
  bool online = true;
  bool powerRequested = false;
  int battery = 100;

  DateTime? get lockEndsAt => native.endsAt ?? session?.endsAt;
  String get lockTitle => session?.title.isNotEmpty == true ? session!.title : (native.title ?? 'امتحان');

  void start() {
    _tick();
    _timer?.cancel();
    _timer = Timer.periodic(const Duration(seconds: 4), (_) => _tick());
  }

  void pauseLight() {
    // عند ذهاب التطبيق للخلفية: أندرويد يكمل النبض من الخدمة الأصلية
    _timer?.cancel();
    _timer = Timer.periodic(const Duration(seconds: 15), (_) => _tick());
  }

  @override
  void dispose() {
    _timer?.cancel();
    BleService.instance.stopScan();
    super.dispose();
  }

  Future<void> refreshNow() => _tick();

  Future<void> _tick() async {
    if (_tickBusy) return;
    _tickBusy = true;
    try {
      final s = SessionStore.instance.current;
      if (s == null) return;
      try {
        battery = await _battery.batteryLevel;
      } catch (_) {}
      native = await LockBridge.instance.state();

      // 1) أحداث الكود الأصلي → طابور → الخادم
      final ev = await LockBridge.instance.drainEvents();
      if (ev.isNotEmpty) await _enqueue(ev);
      await _flushQueue(s.token);

      // 2) النبض والحالة
      final t0 = DateTime.now();
      Map<String, dynamic> res;
      try {
        res = Map<String, dynamic>.from(await Api.instance.rpc('nz_student_state', {
          'p_token': s.token,
          'p_battery': battery,
          'p_status': native.locked ? (native.screenOn ? 'locked' : 'screen_off') : 'open',
          'p_locked': native.locked && native.enforced,
          'p_screen_on': native.screenOn,
        }, const Duration(seconds: 8)) as Map);
        ServerClock.sync(res['server_now'], rtt: DateTime.now().difference(t0));
        _netFailures = 0;
        online = true;
        _stopBleFallback();
      } on ApiError catch (e) {
        if (e.isAuth) {
          if (!native.locked) onSignedOut();
          return;
        }
        if (e.network) {
          _netFailures++;
          online = false;
          if (_netFailures >= 2 && !native.locked) _startBleFallback();
        }
        _updatePhase();
        notifyListeners();
        return;
      }

      // 3) قرار القفل
      final sj = res['session'];
      session = sj == null ? null : StudentSession.fromJson(Map<String, dynamic>.from(sj as Map), Map<String, dynamic>.from(res['me'] as Map));
      final sess = session;

      if (sess != null) {
        // صاحب النظام معفى (ظاهر للمراقب ومسجّل بالمحضر): ما بينقفل جواله
        final exempt = sess.myStatus == 'exempt';
        final active = !exempt && sess.myState != 'no_device' && sess.myState != 'finished';
        final running = active &&
            sess.status == 'running' &&
            sess.endsAt != null &&
            sess.endsAt!.isAfter(ServerClock.now());
        // القفل يبلش من لحظة المسح: قبل ما يكبس الدكتور «ابدأ» الجلسة «تحضير» وما إلها وقت نهاية،
        // فنحط نهاية مؤقتة (مدة الامتحان + ساعة) وبنعدّلها للوقت الحقيقي أول ما يبدأ.
        final waiting = active && sess.status == 'preparing';
        final DateTime? lockEnd = running
            ? sess.endsAt
            : waiting
                ? ServerClock.now().add(Duration(minutes: (sess.durationMin > 0 ? sess.durationMin : 60) + 60))
                : null;
        final endChanged = running &&
            native.locked &&
            native.endsAt != null &&
            native.endsAt!.difference(sess.endsAt!).inSeconds.abs() > 30;
        if (lockEnd != null && (!native.locked || sess.relock || native.sessionId != sess.id || endChanged)) {
          final ok = await LockBridge.instance.startLock(
            endsAt: lockEnd,
            title: sess.title.isEmpty ? 'امتحان' : sess.title,
            sessionId: sess.id,
            bleCode: sess.bleCode,
            bleId: sess.bleId,
          );
          if (!ok && (!native.locked || native.sessionId != sess.id)) await _sendNow(s.token, 'lock_failed', {});
          native = await LockBridge.instance.state();
        }
        if (native.locked) LockBridge.instance.setRunning(running);
        // انتهى الامتحان، أو فكّ المراقب قفل هذا الطالب وحده
        if ((exempt || sess.status == 'ended' || sess.myState == 'finished') && native.locked) {
          await LockBridge.instance.stopLock();
          native = await LockBridge.instance.state();
          if (!exempt && _endNotified != sess.id) {
            _endNotified = sess.id;
            LockBridge.instance.notify(
              sess.status == 'ended' ? 'انتهى الامتحان' : 'المراقب أنهى امتحانك',
              'بتقدر تستخدم جوالك هلأ. بالتوفيق!',
            );
          }
        }
        // المراقب وافق على طلب الإطفاء: نبلّغ الطالب حتى لو شاشته مطفأة
        if (sess.powerApproved && !_powerNotified.contains(sess.id)) {
          _powerNotified.add(sess.id);
          LockBridge.instance.notify('المراقب وافق', 'بتقدر تطفي جوالك هلأ بدون ما ينحسب عليك');
        }
        await LockBridge.instance.setPowerApproved(sess.powerApproved);
        powerRequested = sess.myState == 'power_requested';

        // آيفون: الإعلان بالبلوتوث من Dart حين يكون التطبيق في المقدّمة
        if (Platform.isIOS && sess.status != 'ended' && sess.bleId > 0) {
          await BleService.instance.advertiseStudent(
            code: sess.bleCode, bleId: sess.bleId, battery: battery,
            flags: (native.locked && native.enforced ? 1 : 0) | (native.screenOn ? 2 : 0),
          );
        }
      } else {
        if (Platform.isIOS) await BleService.instance.stopAdvertising();
        // انتهت الجلسة أو حُذفت والجهاز ما زال مقفولاً من الخادم: افتحه
        if (native.locked && (native.sessionId == null || !native.sessionId!.startsWith('ble-'))) {
          await LockBridge.instance.stopLock();
          native = await LockBridge.instance.state();
        }
      }
      _updatePhase();
      notifyListeners();
    } finally {
      _tickBusy = false;
    }
  }

  String? _endNotified;
  final Set<String> _powerNotified = {};

  void _updatePhase() {
    if (native.locked) {
      phase = StudentPhase.locked;
    } else if (session == null) {
      phase = StudentPhase.idle;
    } else if (session!.status == 'ended' || session!.myState == 'finished') {
      phase = StudentPhase.ended;
    } else {
      phase = StudentPhase.checkedIn;
    }
  }

  // ---------- وضع عدم الاتصال: يقفل عند رؤية إعلان «جارٍ» من جهاز المراقب ----------
  void _startBleFallback() {
    if (_bleScanning) return;
    _bleScanning = true;
    BleService.instance.startScan(onBeacon: (b) async {
      if (b.kind != 2 || b.status != 2 || b.endsAt == null) return;
      if (b.rssi < -85) return; // ليس في نفس القاعة
      if (!b.endsAt!.isAfter(DateTime.now())) return;
      if (native.locked) return;
      // إن عرفنا جلسة الطالب من آخر اتصال، نقفل فقط على إعلان نفس الجلسة.
      // إن لم نعرفها (لم يتصل منذ المسح)، نقفل فقط إن كان جهاز المراقب قريباً جداً (نفس القاعة).
      final known = session;
      if (known != null && known.status != 'ended') {
        if (known.bleCode != b.code) return;
      } else if (b.rssi < -65) {
        return;
      }
      await LockBridge.instance.startLock(
        endsAt: b.endsAt!,
        title: known?.title.isNotEmpty == true ? known!.title : 'امتحان',
        sessionId: known?.id ?? 'ble-${b.code}',
        bleCode: b.code,
        bleId: known?.bleId ?? 0,
      );
      native = await LockBridge.instance.state();
      _updatePhase();
      notifyListeners();
    });
  }

  void _stopBleFallback() {
    if (!_bleScanning) return;
    _bleScanning = false;
    BleService.instance.stopScan();
  }

  // ---------- طلب الإطفاء ----------
  Future<void> requestPowerOff(bool cancel) async {
    final s = SessionStore.instance.current;
    if (s == null) return;
    await _sendNow(s.token, cancel ? 'power_cancel' : 'power_request', {});
    powerRequested = !cancel;
    notifyListeners();
    await _tick();
  }

  // ---------- طابور الأحداث (يبقى بعد إعادة التشغيل) ----------
  static const _qKey = 'nz_event_queue';

  Future<void> _enqueue(List<Map<String, dynamic>> events) async {
    final p = await SharedPreferences.getInstance();
    final q = p.getStringList(_qKey) ?? [];
    q.addAll(events.map(jsonEncode));
    if (q.length > 200) q.removeRange(0, q.length - 200);
    await p.setStringList(_qKey, q);
  }

  Future<void> _flushQueue(String token) async {
    final p = await SharedPreferences.getInstance();
    final q = p.getStringList(_qKey) ?? [];
    if (q.isEmpty) return;
    final left = <String>[];
    for (var i = 0; i < q.length; i++) {
      final e = jsonDecode(q[i]) as Map<String, dynamic>;
      try {
        await Api.instance.rpc('nz_student_event', {
          'p_token': token,
          'p_type': e['type'],
          'p_detail': e['detail'] ?? {},
          'p_battery': e['battery'],
          'p_at': e['at'] is int ? DateTime.fromMillisecondsSinceEpoch(e['at'] as int).toUtc().toIso8601String() : null,
        }, const Duration(seconds: 6));
      } on ApiError catch (err) {
        if (err.network) {
          left.addAll(q.sublist(i));
          break;
        }
        // خطأ غير شبكي (حدث غير صالح): نتجاهله
      }
    }
    await p.setStringList(_qKey, left);
  }

  Future<void> _sendNow(String token, String type, Map<String, dynamic> detail) async {
    await _enqueue([
      {'type': type, 'detail': detail, 'battery': battery, 'at': DateTime.now().millisecondsSinceEpoch}
    ]);
    await _flushQueue(token);
  }
}
