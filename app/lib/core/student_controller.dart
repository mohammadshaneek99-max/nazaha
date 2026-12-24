import 'dart:async';
import 'dart:io';
import 'dart:math' show Random;

import 'package:battery_plus/battery_plus.dart';
import 'package:flutter/foundation.dart';

import 'api.dart';
import 'ble.dart';
import 'event_queue.dart';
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
        relock = me['relock'] == true,
        powerApproved = me['power_approved'] == true,
        durationMin = (s['duration_min'] as num?)?.toInt() ?? 0;

  String get title => [courseName, hallName].whereType<String>().where((e) => e.isNotEmpty).join(' - ');
}

/// Student-side loop: heartbeat, lock decisions, event queue and the offline Bluetooth fallback.
class StudentController extends ChangeNotifier {
  StudentController({required this.onSignedOut});
  final VoidCallback onSignedOut;

  final _battery = Battery();
  Timer? _timer;
  bool _tickBusy = false;
  int _netFailures = 0;
  bool _bleScanning = false;
  bool _disposed = false;

  StudentPhase phase = StudentPhase.idle;
  StudentSession? session;
  NativeLockState native = const NativeLockState(locked: false);
  bool online = true;
  bool powerRequested = false;
  int battery = 100;

  DateTime? get lockEndsAt => native.endsAt ?? session?.endsAt;
  String get lockTitle => session?.title.isNotEmpty == true ? session!.title : (native.title ?? 'امتحان');

  void start() {
    _light = false;
    _schedule(Duration.zero);
  }

  /// Android's native service carries the heartbeat in the background, so Dart can slow down.
  void pauseLight() {
    _light = true;
    _schedule(_interval);
  }

  bool _light = false;
  static final _random = Random();

  /// How long until the next request. Fast at the door, where the student waits to see that the
  /// scan went through; slower once he is in a session, where the server only needs a sign of life
  /// every 30 seconds. A server that fails is asked less often, and phones do not ask in step.
  Duration get _interval {
    final waiting = phase == StudentPhase.idle || phase == StudentPhase.ended;
    final base = _light ? 15 : (waiting ? 4 : 8);
    // One doubling only: a phone back on the network should show up again within seconds.
    final seconds = base << _netFailures.clamp(0, 1);
    return Duration(milliseconds: seconds * 1000 + _random.nextInt(1000));
  }

  void _schedule(Duration after) {
    _timer?.cancel();
    if (_disposed) return;
    _timer = Timer(after, () async {
      await _tick();
      _schedule(_interval);
    });
  }

  @override
  void dispose() {
    _disposed = true;
    _timer?.cancel();
    BleService.instance.stopScan();
    if (Platform.isIOS) unawaited(BleService.instance.stopAdvertising());
    super.dispose();
  }

  Future<void> refreshNow() => _tick();

  /// The student signed out, or somebody else signed in, while a request was on its way.
  bool _isStale(SessionData s) => _disposed || SessionStore.instance.current?.token != s.token;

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

      await EventQueue.instance.add(s.account.id, await LockBridge.instance.drainEvents());
      // A phone set to the wrong time would file its events under another exam.
      if (ServerClock.synced) await EventQueue.instance.flush(s.account.id, s.token);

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
        if (_isStale(s)) return;
        final firstSync = !ServerClock.synced;
        ServerClock.sync(res['server_now'], rtt: DateTime.now().difference(t0));
        if (firstSync) await EventQueue.instance.flush(s.account.id, s.token);
        _netFailures = 0;
        online = true;
        _stopBleFallback();
      } on ApiError catch (e) {
        if (_isStale(s)) return;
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

      final sj = res['session'];
      session = sj == null ? null : StudentSession.fromJson(Map<String, dynamic>.from(sj as Map), Map<String, dynamic>.from(res['me'] as Map));
      final sess = session;

      if (sess != null) {
        final active = sess.myState != 'no_device' && sess.myState != 'finished';
        final running = active &&
            sess.status == 'running' &&
            sess.endsAt != null &&
            sess.endsAt!.isAfter(ServerClock.now());
        // Lock from check-in. A preparing session has no end time yet, so use duration + 1 h
        // and correct it as soon as the proctor starts the exam.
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
          native = await LockBridge.instance.state();
          // Android also answers false in monitor mode, where the lock did start.
          if (!ok && !native.locked) await _sendNow(s, 'lock_failed');
        }
        if (native.locked) unawaited(LockBridge.instance.setRunning(running));
        if ((sess.status == 'ended' || !active) && native.locked) {
          await LockBridge.instance.stopLock();
          native = await LockBridge.instance.state();
          if (_endNotified != sess.id) {
            _endNotified = sess.id;
            unawaited(LockBridge.instance.notify(
              sess.status == 'ended' ? 'انتهى الامتحان' : 'المراقب أنهى امتحانك',
              'بتقدر تستخدم جوالك هلأ. بالتوفيق!',
            ));
          }
        }
        if (sess.powerApproved && !_powerNotified.contains(sess.id)) {
          _powerNotified.add(sess.id);
          unawaited(LockBridge.instance.notify('المراقب وافق', 'بتقدر تطفي جوالك هلأ بدون ما ينحسب عليك'));
        }
        await LockBridge.instance.setPowerApproved(sess.powerApproved);
        powerRequested = sess.myState == 'power_requested';

        // iOS advertises from Dart while foregrounded; Android advertises natively.
        if (Platform.isIOS) {
          if (active && sess.status != 'ended' && sess.bleId > 0) {
            await BleService.instance.advertiseStudent(
              code: sess.bleCode, bleId: sess.bleId, battery: battery,
              flags: (native.locked && native.enforced ? 1 : 0) | (native.screenOn ? 2 : 0),
            );
          } else {
            await BleService.instance.stopAdvertising();
          }
        }
      } else {
        if (Platform.isIOS) await BleService.instance.stopAdvertising();
        // The exam ended, was deleted, or the phone only heard the beacon of a hall its owner is not in.
        if (native.locked) {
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
    } else if (session!.myState == 'no_device') {
      // Recorded without a phone, so this one was never scanned.
      phase = StudentPhase.idle;
    } else {
      phase = StudentPhase.checkedIn;
    }
  }

  /// Without internet the phone locks on a "running" beacon from the proctor's phone.
  void _startBleFallback() {
    if (_bleScanning) return;
    _bleScanning = true;
    BleService.instance.startScan(onBeacon: (b) async {
      if (b.kind != 2 || b.status != 2 || b.endsAt == null) return;
      if (b.rssi < -85) return; // not in the same hall
      if (!b.endsAt!.isAfter(ServerClock.now())) return;
      if (native.locked) return;
      // Known session: only that session's beacon counts. Unknown (no contact since
      // check-in): require the proctor's phone to be very close.
      final known = session;
      if (known != null && known.status != 'ended') {
        if (known.bleCode != b.code) return;
        // Released by the proctor: walking out of coverage must not lock the phone again.
        if (known.myState == 'finished' || known.myState == 'no_device') return;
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
      if (native.locked) {
        // The beacon says the exam is running, so leaving the app rings here too.
        await LockBridge.instance.setRunning(true);
        _stopBleFallback();
      }
      if (_disposed) return;
      _updatePhase();
      notifyListeners();
    });
  }

  void _stopBleFallback() {
    if (!_bleScanning) return;
    _bleScanning = false;
    BleService.instance.stopScan();
  }

  Future<void> requestPowerOff(bool cancel) async {
    final s = SessionStore.instance.current;
    if (s == null) return;
    await _sendNow(s, cancel ? 'power_cancel' : 'power_request');
    powerRequested = !cancel;
    notifyListeners();
    await _tick();
  }

  Future<void> _sendNow(SessionData s, String type) async {
    await EventQueue.instance.add(s.account.id, [
      {'type': type, 'battery': battery, 'at': DateTime.now().millisecondsSinceEpoch}
    ]);
    await EventQueue.instance.flush(s.account.id, s.token);
  }
}
