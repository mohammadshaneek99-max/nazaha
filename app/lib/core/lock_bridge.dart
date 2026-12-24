import 'package:flutter/services.dart';

import '../config.dart';
import 'server_clock.dart';

/// Bridge to the native lock implementations:
/// android/app/src/main/kotlin/jo/nazaha/MainActivity.kt and ios/Runner/AppDelegate.swift.
class LockBridge {
  LockBridge._();
  static final LockBridge instance = LockBridge._();

  static const _ch = MethodChannel('nazaha/lock');

  /// A platform without the method, or one that fails it, answers null; callers choose the fallback.
  Future<T?> _call<T>(String method, [Map<String, Object?>? args]) async {
    try {
      return await _ch.invokeMethod<T>(method, args);
    } on MissingPluginException {
      return null;
    } on PlatformException {
      return null;
    }
  }

  /// Native code needs the token to keep sending heartbeats in the background.
  Future<void> configure(String token) => _call('configure', {
        'url': AppConfig.supabaseUrl,
        'key': AppConfig.supabaseKey,
        'token': token,
      });

  Future<void> clear() => _call('clear');

  /// Native code words its own notifications, so it follows the language the app is using.
  Future<void> setLanguage(String code) => _call('setLanguage', {'code': code});

  /// Keys differ per platform.
  Future<Map<String, bool>> permissions() async {
    final r = await _call<Map<Object?, Object?>>('permissions');
    if (r == null) return {};
    return r.map((k, v) => MapEntry(k.toString(), v == true));
  }

  Future<bool> request(String kind) async => (await _call<bool>('request', {'kind': kind})) ?? false;

  Future<bool> startLock({
    required DateTime endsAt,
    required String title,
    required String sessionId,
    required int bleCode,
    required int bleId,
  }) async =>
      (await _call<bool>('startLock', {
        // Native code compares with the phone's own clock.
        'endsAtMs': ServerClock.toDevice(endsAt).millisecondsSinceEpoch,
        'title': title,
        'sessionId': sessionId,
        'bleCode': bleCode,
        'bleId': bleId,
      })) ??
      false;

  Future<void> stopLock() => _call('stopLock');

  /// iOS: the proctor's phone connects over Bluetooth to the students of the session with [code] and
  /// reads their state every few seconds. iOS runs a student's app for each read, screen off included.
  /// [session] is the one on screen: a push for it is not shown while its list is open.
  Future<void> proctorLink(bool on, {int code = 0, String? session}) =>
      _call('proctorLink', {'on': on, 'code': code, 'session': session});

  /// iOS: what the link read since the last call, one map per student: `b` number, `bat`, `f`, `rssi`.
  Future<List<Map<String, dynamic>>> linkStates() async {
    final r = await _call<List<Object?>>('linkStates');
    if (r == null) return [];
    return r.map((e) => Map<String, dynamic>.from(e as Map)).toList();
  }

  /// Arms the leave-app bell only once the exam has started, not at check-in.
  Future<void> setRunning(bool v) => _call('setRunning', {'value': v});

  /// Plays the proctor's chime on the alarm channel, so it is audible in silent mode.
  /// [quiet] vibrates without the sound. [network] uses the pattern for a lost connection,
  /// so the proctor can tell it from a student's alert without looking.
  Future<void> ring({bool quiet = false, bool network = false}) => _call('ring', {'quiet': quiet, 'network': network});

  /// [id] makes a later notification, or the server's push, for the same alert replace this one.
  /// A tap on a notification with a [session] opens that session.
  Future<void> notify(String title, String body, {String? id, String? session}) =>
      _call('notify', {'title': title, 'body': body, 'id': id, 'session': session});

  /// iOS: this phone's address at Apple's push service, or null when Apple gave none.
  Future<PushDevice?> pushToken() async {
    final r = await _call<Map<Object?, Object?>>('pushToken');
    final token = r?['token'], env = r?['env'];
    return token is String && env is String ? PushDevice(token, env) : null;
  }

  /// The session of the notification the proctor tapped, once.
  Future<String?> takePushSession() => _call<String>('takePushSession');

  /// Called when a notification is tapped while the app is running.
  void onPushOpened(void Function() handler) {
    _ch.setMethodCallHandler((call) async {
      if (call.method == 'pushOpened') handler();
    });
  }

  Future<void> setPowerApproved(bool v) => _call('setPowerApproved', {'value': v});

  Future<NativeLockState> state() async {
    final r = await _call<Map<Object?, Object?>>('state');
    if (r == null) return const NativeLockState(locked: false);
    return NativeLockState(
      locked: r['locked'] == true,
      // Older native builds do not report `enforced`; treat them as enforced when locked.
      enforced: r.containsKey('enforced') ? r['enforced'] == true : r['locked'] == true,
      endsAt: r['endsAtMs'] is int
          ? ServerClock.toServer(DateTime.fromMillisecondsSinceEpoch(r['endsAtMs'] as int))
          : null,
      title: r['title'] as String?,
      sessionId: r['sessionId'] as String?,
      screenOn: r['screenOn'] != false,
    );
  }

  /// Events queued natively while Dart was not running (exit attempts, shutdowns, boots).
  Future<List<Map<String, dynamic>>> drainEvents() async {
    final r = await _call<List<Object?>>('drainEvents');
    if (r == null) return [];
    return r.map((e) => Map<String, dynamic>.from(e as Map)).toList();
  }

  /// iOS only: without a passcode iOS cannot tell a dark screen from leaving the app.
  Future<bool> hasPasscode() async => (await _call<bool>('hasPasscode')) ?? true;

  /// Always true on Android, which does not use Guided Access.
  Future<bool> guidedAccessOn() async => (await _call<bool>('guidedAccess')) ?? true;
}

class PushDevice {
  final String token;

  /// `production` or `sandbox`: which of Apple's servers knows the token.
  final String env;
  const PushDevice(this.token, this.env);
}

class NativeLockState {
  /// The app has requested a lock.
  final bool locked;

  /// The lock is actually enforced (Assessment Mode / Guided Access, or the Android guard service).
  /// Proctors only ever see "locked" when this is true.
  final bool enforced;
  final DateTime? endsAt;
  final String? title;
  final String? sessionId;
  final bool screenOn;
  const NativeLockState({required this.locked, bool? enforced, this.endsAt, this.title, this.sessionId, this.screenOn = true})
      : enforced = enforced ?? locked;
}
