import 'dart:io';

import 'package:flutter/services.dart';

import '../config.dart';

/// جسر إلى كود القفل الأصلي:
/// أندرويد: android/app/src/main/kotlin/jo/nazaha/*.kt
/// آيفون:   ios/Runner/AppDelegate.swift (class NazahaLock)
class LockBridge {
  LockBridge._();
  static final LockBridge instance = LockBridge._();

  static const _ch = MethodChannel('nazaha/lock');

  Future<T?> _call<T>(String m, [dynamic args]) async {
    try {
      return await _ch.invokeMethod<T>(m, args);
    } on MissingPluginException {
      return null;
    } on PlatformException {
      return null;
    }
  }

  /// يمرر بيانات الاتصال حتى يرسل الكود الأصلي النبض في الخلفية.
  Future<void> configure(String token) => _call('configure', {
        'url': AppConfig.supabaseUrl,
        'key': AppConfig.supabaseKey,
        'token': token,
        'companyId': AppConfig.bleCompanyId,
      });

  Future<void> clear() => _call('clear');

  /// الأذونات المطلوبة وحالتها. المفاتيح تختلف حسب النظام.
  Future<Map<String, bool>> permissions() async {
    final r = await _call<Map>('permissions');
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
        'endsAtMs': endsAt.millisecondsSinceEpoch,
        'title': title,
        'sessionId': sessionId,
        'bleCode': bleCode,
        'bleId': bleId,
      })) ??
      false;

  Future<void> stopLock() => _call('stopLock');

  /// آيفون: التطبيق بيضل شغّال بالخلفية (المراقب والامتحان جاري) عشان يوصله الجرس وجواله مقفول.
  Future<void> keepAlive(bool on) => _call('keepAlive', {'on': on});

  /// الطالب: الامتحان بدأ فعلاً (مش بس انمسح)، فالجرس بيرن إذا طلع من التطبيق.
  Future<void> setRunning(bool v) => _call('setRunning', {'value': v});

  /// جرس قوي بيشتغل حتى على الصامت.
  Future<void> ring([String sound = 'doctor_chime']) => _call('ring', {'sound': sound});

  /// إشعار على الجوال (بيبين لما التطبيق مش مفتوح قدامه).
  Future<void> notify(String title, String body) => _call('notify', {'title': title, 'body': body});

  Future<void> setPowerApproved(bool v) => _call('setPowerApproved', {'value': v});

  Future<NativeLockState> state() async {
    final r = await _call<Map>('state');
    if (r == null) return const NativeLockState(locked: false);
    return NativeLockState(
      locked: r['locked'] == true,
      // النسخ الأصلية القديمة ما بترجع enforced: نعتبرها مثل locked
      enforced: r.containsKey('enforced') ? r['enforced'] == true : r['locked'] == true,
      endsAt: r['endsAtMs'] is int ? DateTime.fromMillisecondsSinceEpoch(r['endsAtMs'] as int) : null,
      title: r['title'] as String?,
      sessionId: r['sessionId'] as String?,
      screenOn: r['screenOn'] != false,
    );
  }

  /// الأحداث المخزنة في الكود الأصلي (محاولة خروج، إطفاء، إقلاع...).
  Future<List<Map<String, dynamic>>> drainEvents() async {
    final r = await _call<List>('drainEvents');
    if (r == null) return [];
    return r.map((e) => Map<String, dynamic>.from(e as Map)).toList();
  }

  Future<int?> battery() => _call<int>('battery');

  /// آيفون: هل «الوصول الموجّه» شغّال هسا؟ (أندرويد ما بيحتاجه: يرجع true)
  Future<bool> guidedAccessOn() async => (await _call<bool>('guidedAccess')) ?? true;

  static bool get supported => Platform.isAndroid || Platform.isIOS;
}

class NativeLockState {
  /// الامتحان جارٍ على الجهاز (التطبيق طلب القفل).
  final bool locked;

  /// القفل مطبّق فعلاً: وضع الامتحان أو الوصول الموجّه (آيفون)، أو خدمة الحارس (أندرويد).
  /// المراقب ما بيشوف «مقفول» إلا إذا هذا صحيح.
  final bool enforced;
  final DateTime? endsAt;
  final String? title;
  final String? sessionId;
  final bool screenOn;
  const NativeLockState({required this.locked, bool? enforced, this.endsAt, this.title, this.sessionId, this.screenOn = true})
      : enforced = enforced ?? locked;
}
