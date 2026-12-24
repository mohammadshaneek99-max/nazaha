import 'package:flutter/material.dart';

import '../../l10n/l10n.dart';

/// Text colours for the student's screens. The brand green, red and amber are too faint for small
/// text inside a tinted pill, and the amber made for white pages is unreadable on the dark exam screen.
abstract final class StudentInk {
  static const green = Color(0xFF0C6F34);
  static const red = Color(0xFFB42318);
  static const amber = Color(0xFF9A3D07);
  static const amberOnDark = Color(0xFFF5A524);
}

/// A clock time as students say it: `1:48 م`, or `1:48 PM` in English.
String clockTime(DateTime t) {
  final hour = t.hour % 12 == 0 ? 12 : t.hour % 12;
  return '$hour:${t.minute.toString().padLeft(2, '0')} ${t.hour < 12 ? tr.clockAm : tr.clockPm}';
}

/// A count of minutes with the noun in the form the language needs for that number.
String minutesLabel(int minutes) => minutes <= 0 ? tr.minutesLessThanOne : tr.minutesCount(minutes);

/// What the record holds against the student, in his words rather than the proctor's.
/// [status] is what the proctor's list showed when the violation was recorded.
String recordedReason(String? status) => switch (status) {
      'screen_opened' => tr.reasonScreenOpened,
      'exit_attempt' => tr.reasonExitAttempt,
      'not_locked' => tr.reasonNotLocked,
      'unlocked_boot' => tr.reasonUnlockedBoot,
      'unexpected_shutdown' => tr.reasonUnexpectedShutdown,
      'offline' => tr.reasonOffline,
      'device_detected' => tr.reasonDeviceDetected,
      'unseen' || 'asleep_check' => tr.reasonUnseen,
      'phone_moved' => tr.reasonPhoneMoved,
      'camera_opened' => tr.reasonCameraOpened,
      'screen_lit' => tr.reasonScreenLit,
      'call_connected' => tr.reasonCallConnected,
      'monitor_gap' => tr.reasonMonitorGap,
      'app_covered' => tr.reasonAppCovered,
      // No alert from the phone: the proctor recorded what he saw in the hall.
      _ => tr.reasonByProctor,
    };
