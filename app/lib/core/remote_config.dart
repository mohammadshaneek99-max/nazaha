import 'dart:convert';

import 'package:shared_preferences/shared_preferences.dart';

import '../config.dart';
import 'api.dart';

/// إعدادات بتيجي من السيرفر (حالياً: «الدخول بحساب الجامعة»).
/// آخر نسخة ناجحة بتنحفظ على الجهاز، فلو طلب واحد فشل ما بيختفي الزر.
class RemoteConfig {
  static const _key = 'nz_remote_config';

  static Future<void> loadCached() async {
    try {
      final p = await SharedPreferences.getInstance();
      final raw = p.getString(_key);
      if (raw != null) AppConfig.applyRemote(Map<String, dynamic>.from(jsonDecode(raw) as Map));
    } catch (_) {}
  }

  /// بيرجّع true إذا وصل رد من السيرفر.
  static Future<bool> refresh([Duration timeout = const Duration(seconds: 6)]) async {
    try {
      final r = await Api.instance.rpc('nz_app_config', const {}, timeout);
      if (r is! Map) return false;
      final m = Map<String, dynamic>.from(r);
      AppConfig.applyRemote(m);
      final p = await SharedPreferences.getInstance();
      await p.setString(_key, jsonEncode(m));
      return true;
    } catch (_) {
      return false;
    }
  }
}
