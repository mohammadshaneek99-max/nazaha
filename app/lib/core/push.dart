import 'dart:convert';

import 'package:crypto/crypto.dart';
import 'package:flutter/foundation.dart';

import '../l10n/l10n.dart';
import 'api.dart';
import 'lock_bridge.dart';
import 'session_store.dart';

typedef PushRpc = Future<dynamic> Function(String fn, Map<String, dynamic> args);

/// Alert pushes for a proctor's iPhone: the server rings the phone when this app is asleep or closed.
/// Android has no push yet (it needs Firebase); there the bridge answers null and nothing is registered.
class Push {
  Push({PushRpc? rpc}) : _rpc = rpc ?? Api.instance.rpc;
  static final Push instance = Push();

  final PushRpc _rpc;

  /// The session a tapped notification asks for, until a screen opens it.
  final ValueNotifier<String?> opened = ValueNotifier(null);

  String? _registered;

  /// What the server's push and this app's own notification for one student both carry, so the phone
  /// shows and rings one of them. Must match nazaha.push_alert_id in the database.
  static String alertId(String sessionId, String accountId) =>
      md5.convert(utf8.encode('$sessionId:$accountId')).toString();

  /// Registers this phone for the signed-in proctor. Safe to call on every session: the server is told
  /// again only when the sign-in, Apple's token or the language changed.
  Future<void> register() async {
    final token = SessionStore.instance.current?.token;
    final device = await LockBridge.instance.pushToken();
    if (token == null || device == null) return;
    final lang = AppLanguage.instance.locale.languageCode == 'ar' ? 'ar' : 'en';
    final key = '$token ${device.token} ${device.env} $lang';
    if (key == _registered) return;
    try {
      await _rpc('nz_push_register', {
        'p_token': token,
        'p_push_token': device.token,
        'p_platform': 'ios',
        'p_env': device.env,
        'p_lang': lang,
      });
      _registered = key;
    } on ApiError {
      // Best effort: without it the app's own notifications still work while it runs.
    }
  }

  /// Before signing out, so the next alert does not ring a phone nobody is signed in on.
  Future<void> unregister() async {
    final token = SessionStore.instance.current?.token;
    _registered = null;
    if (token == null) return;
    try {
      await _rpc('nz_push_unregister', {'p_token': token});
    } on ApiError {
      // The server drops the token with the sign-in anyway.
    }
  }

  /// Tells the server this app shows the alerts of the list it fetched at [listTime] (server time),
  /// so it does not push them to this phone as well.
  Future<void> seen(DateTime listTime) async {
    final token = SessionStore.instance.current?.token;
    if (token == null || _registered == null) return;
    try {
      await _rpc('nz_push_seen', {'p_token': token, 'p_at': listTime.toUtc().toIso8601String()});
    } on ApiError {
      // The push then arrives too and replaces the app's notification.
    }
  }

  /// Starts listening for taps, and picks up the one that launched the app.
  void listen() {
    LockBridge.instance.onPushOpened(_takeOpened);
    _takeOpened();
  }

  Future<void> _takeOpened() async {
    final session = await LockBridge.instance.takePushSession();
    if (session != null) opened.value = session;
  }
}
