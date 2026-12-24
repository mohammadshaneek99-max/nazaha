import 'dart:io';

import 'package:permission_handler/permission_handler.dart';

import '../../core/lock_bridge.dart';
import '../../l10n/l10n.dart';

/// The two system permissions a student's phone needs: Bluetooth, so the proctor's phone finds it in
/// the hall, and notifications, which tell the student the exam ended or a request was answered.
enum StudentPermission {
  bluetooth,
  notifications;

  String get problem => switch (this) {
        bluetooth => tr.permBluetoothProblem,
        notifications => tr.permNotificationsProblem,
      };

  String get why => switch (this) {
        bluetooth => tr.permBluetoothWhy,
        notifications => tr.permNotificationsWhy,
      };

  static List<Permission> get _radio => Platform.isAndroid
      ? [Permission.bluetoothAdvertise, Permission.bluetoothScan, Permission.bluetoothConnect]
      : [Permission.bluetooth];

  /// Asks before any exam, so no system dialog covers the app at the hall door.
  /// On iOS a permission already answered is not asked again, so this is safe on every launch.
  static Future<void> ask({required bool firstRun}) async {
    if (Platform.isIOS) {
      await [Permission.notification, Permission.bluetooth].request();
    } else if (firstRun) {
      // One native request for both: Android drops a second dialog while the first is showing.
      await LockBridge.instance.request('bluetooth');
    }
  }

  static Future<List<StudentPermission>> missing() async {
    final radio = await Future.wait(_radio.map((p) => p.status));
    final notify = await Permission.notification.status;
    return [
      if (radio.any((s) => !s.isGranted)) bluetooth,
      if (!notify.isGranted && !notify.isProvisional) notifications,
    ];
  }
}
