import 'dart:io';

import 'package:device_info_plus/device_info_plus.dart';

import '../config.dart';

/// Device description sent at sign-in; shown to administrators on the devices page.
Future<Map<String, dynamic>> deviceMeta() async {
  final info = DeviceInfoPlugin();
  String platform = 'other';
  String model = '';
  try {
    if (Platform.isAndroid) {
      platform = 'android';
      final a = await info.androidInfo;
      model = '${a.manufacturer} ${a.model} (Android ${a.version.release})';
    } else if (Platform.isIOS) {
      platform = 'ios';
      final i = await info.iosInfo;
      model = '${i.utsname.machine} (iOS ${i.systemVersion})';
    }
  } catch (_) {
    // Descriptive only: sign-in goes on with the defaults above.
  }
  return {'platform': platform, 'model': model, 'app_version': AppConfig.appVersion};
}
