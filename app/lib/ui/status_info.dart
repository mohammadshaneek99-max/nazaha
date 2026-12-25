import 'package:flutter/material.dart';

import '../l10n/l10n.dart';
import 'theme.dart';

/// Label and colour for each value returned by `nazaha.student_status`.
/// Red rings the proctor's alarm, amber asks for a check in person, grey needs no action.
class StatusInfo {
  final String label;
  final Color color;
  final bool red;

  const StatusInfo(this.label, this.color, {this.red = false});

  static StatusInfo of(String status) => switch (status) {
        'ready' => StatusInfo(tr.statusReady, Nz.greenInk),
        'asleep' => StatusInfo(tr.statusAsleep, Nz.greenInk),
        'locked' => StatusInfo(tr.statusLocked, Nz.amber),
        // iOS cannot tell a sleeping screen from a powered-off phone.
        'asleep_check' => StatusInfo(tr.statusAsleepCheck, Nz.amber),
        // Reports itself locked, but the proctor's phone has not heard its beacon.
        'unseen' => StatusInfo(tr.statusUnseen, Nz.amber),
        // Signs of use without unlocking: a reason to look, not proof.
        'phone_moved' => StatusInfo(tr.statusPhoneMoved, Nz.amber),
        'camera_opened' => StatusInfo(tr.statusCameraOpened, Nz.amber),
        'screen_lit' => StatusInfo(tr.statusScreenLit, Nz.amber),
        'call_connected' => StatusInfo(tr.statusCallConnected, Nz.amber),
        'monitor_gap' => StatusInfo(tr.statusMonitorGap, Nz.amber),
        'app_covered' => StatusInfo(tr.statusAppCovered, Nz.amber),
        'power_requested' => StatusInfo(tr.statusPowerRequested, Nz.amber),
        'violation' => StatusInfo(tr.statusViolation, Nz.red, red: true),
        'screen_opened' => StatusInfo(tr.statusScreenOpened, Nz.red, red: true),
        'exit_attempt' => StatusInfo(tr.statusExitAttempt, Nz.red, red: true),
        'not_locked' => StatusInfo(tr.statusNotLocked, Nz.red, red: true),
        // Still needs the proctor, but it is the network's fault more often than the student's.
        'offline' => StatusInfo(tr.statusOffline, Nz.blue, red: true),
        'unlocked_boot' => StatusInfo(tr.statusUnlockedBoot, Nz.red, red: true),
        'device_detected' => StatusInfo(tr.statusDeviceDetected, Nz.red, red: true),
        'unexpected_shutdown' => StatusInfo(tr.statusUnexpectedShutdown, Nz.red, red: true),
        'powered_off' => StatusInfo(tr.statusPoweredOff, Nz.muted),
        'battery_dead' => StatusInfo(tr.statusBatteryDead, Nz.muted),
        'no_device' => StatusInfo(tr.statusNoDevice, Nz.muted),
        'finished' => StatusInfo(tr.statusFinished, Nz.muted),
        _ => StatusInfo(status, Nz.muted),
      };
}
