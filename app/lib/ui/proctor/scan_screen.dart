import 'dart:async';

import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:mobile_scanner/mobile_scanner.dart';
import 'package:permission_handler/permission_handler.dart';

import '../../core/api.dart';
import '../../core/proctor_controller.dart';
import '../../l10n/l10n.dart';
import '../theme.dart';
import '../widgets.dart';
import 'proctor_notices.dart';

/// Checks a queue of students in without a tap: the camera stays open and the last name shows under it.
class ScanScreen extends StatefulWidget {
  final ProctorController controller;
  const ScanScreen({super.key, required this.controller});
  @override
  State<ScanScreen> createState() => _ScanScreenState();
}

class _ScanScreenState extends State<ScanScreen> {
  final _cam = MobileScannerController(
    // Not noDuplicates: a code first seen while another is being sent would never be reported again.
    detectionSpeed: DetectionSpeed.normal,
    detectionTimeoutMs: 300,
    formats: const [BarcodeFormat.qrCode],
  );
  final _gate = ScanGate();
  Map<String, dynamic>? _last;
  String? _error;
  bool _sending = false;

  @override
  void dispose() {
    _cam.dispose();
    super.dispose();
  }

  Future<void> _onDetect(BarcodeCapture cap) async {
    // Two phones can be in the picture: the first may be the student who was just checked in.
    final raw = cap.barcodes
        .map((b) => b.rawValue)
        .whereType<String>()
        .where((v) => v.startsWith('NZ1.') && _gate.enter(v))
        .firstOrNull;
    if (raw == null) return;
    setState(() => _sending = true);
    try {
      final r = await widget.controller.checkin(raw);
      unawaited(HapticFeedback.mediumImpact());
      if (mounted) {
        setState(() {
          _last = r;
          _error = null;
          _sending = false;
        });
      }
      _gate.leave(done: true);
    } catch (e) {
      // Replaces the previous student's green mark, so nobody walks in under it.
      unawaited(HapticFeedback.vibrate());
      if (mounted) {
        setState(() {
          _error = e is ApiError ? e.message : tr.scanDidNotWork;
          _sending = false;
        });
      }
      await Future<void>.delayed(const Duration(milliseconds: 800));
      _gate.leave(done: false);
    }
  }

  @override
  Widget build(BuildContext context) => ScanLayout(
        controller: widget.controller,
        camera: MobileScanner(
          controller: _cam,
          onDetect: _onDetect,
          errorBuilder: (_, e, __) => _CameraError(
            denied: e.errorCode == MobileScannerErrorCode.permissionDenied,
            onRetry: _cam.start,
          ),
        ),
        last: _last,
        error: _error,
        sending: _sending,
      );
}

class _CameraError extends StatelessWidget {
  final bool denied;
  final VoidCallback onRetry;
  const _CameraError({required this.denied, required this.onRetry});

  @override
  Widget build(BuildContext context) => ColoredBox(
        color: Colors.black,
        child: Center(
          child: Padding(
            padding: const EdgeInsets.all(24),
            child: Column(mainAxisSize: MainAxisSize.min, children: [
              Text(
                denied ? tr.scanCameraDenied : tr.scanCameraFailed,
                textAlign: TextAlign.center,
                style: const TextStyle(color: Colors.white),
              ),
              if (denied) TextButton(onPressed: openAppSettings, child: Text(tr.openSettings, style: const TextStyle(color: Colors.white))),
              TextButton(onPressed: onRetry, child: Text(tr.retry, style: const TextStyle(color: Colors.white))),
            ]),
          ),
        ),
      );
}

/// Decides which codes reach the server. Codes rotate, so the phone itself is remembered:
/// a student who lingers in front of the camera is checked in once.
class ScanGate {
  static const _afterDone = Duration(seconds: 15);
  // Long enough to read why it failed before the same phone is tried again.
  static const _afterFailure = Duration(seconds: 3);

  final DateTime Function() _now;
  ScanGate({DateTime Function()? clock}) : _now = clock ?? DateTime.now;

  final Map<String, DateTime> _pausedUntil = {};
  String? _current;

  /// [raw] is `NZ1.<device>.<step>.<signature>`.
  bool enter(String raw) {
    if (_current != null) return false;
    final device = raw.split('.')[1];
    final until = _pausedUntil[device];
    if (until != null && _now().isBefore(until)) return false;
    _current = device;
    return true;
  }

  void leave({required bool done}) {
    _pausedUntil[_current!] = _now().add(done ? _afterDone : _afterFailure);
    _current = null;
  }
}

class ScanLayout extends StatelessWidget {
  final ProctorController controller;
  final Widget camera;
  final Map<String, dynamic>? last;
  final String? error;
  final bool sending;
  const ScanLayout({
    super.key,
    required this.controller,
    required this.camera,
    this.last,
    this.error,
    this.sending = false,
  });

  Widget _status() {
    if (sending) {
      return Text(tr.scanCheckingIn,
          textAlign: TextAlign.center, style: const TextStyle(color: Nz.muted, fontWeight: FontWeight.w600));
    }
    if (error != null) {
      return Row(children: [
        const Icon(Icons.cancel_rounded, size: 40, color: Nz.red),
        const SizedBox(width: 14),
        Expanded(
          child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
            Text(tr.scanNotScanned, style: const TextStyle(fontSize: 19, fontWeight: FontWeight.w700, color: Nz.red)),
            Text(error!, style: const TextStyle(color: Nz.muted, fontSize: 13.5)),
          ]),
        ),
      ]);
    }
    if (last == null) {
      return Text(tr.scanPointCamera, textAlign: TextAlign.center, style: const TextStyle(color: Nz.muted));
    }
    return ScanResult(key: ValueKey(last!['account_id']), controller: controller, student: last!);
  }

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      appBar: AppBar(
        title: AnimatedBuilder(animation: controller, builder: (_, __) => Text(tr.scanCount(controller.students.length))),
      ),
      body: Column(children: [
        if (controller.securityTest) const SecurityTestStrip(),
        Expanded(
          child: Stack(fit: StackFit.expand, children: [
            camera,
            IgnorePointer(
              child: Center(
                child: Container(
                  width: 240, height: 240,
                  decoration: BoxDecoration(border: Border.all(color: Colors.white, width: 2), borderRadius: BorderRadius.circular(16)),
                ),
              ),
            ),
          ]),
        ),
        Container(
          color: Colors.white,
          width: double.infinity,
          padding: const EdgeInsets.all(20),
          // Keeps the camera from resizing with every student.
          constraints: const BoxConstraints(minHeight: 116),
          alignment: Alignment.center,
          child: SafeArea(
            top: false,
            child: _status(),
          ),
        ),
      ]),
    );
  }
}

/// The student who was just checked in. Informs only: nothing here waits for the proctor.
class ScanResult extends StatelessWidget {
  final ProctorController controller;
  final Map<String, dynamic> student;
  const ScanResult({super.key, required this.controller, required this.student});

  /// Whether the phone itself entered exam mode, taken from the polled hall list.
  (String, Color) _phone() {
    final s = controller.students.where((s) => s.accountId == student['account_id']).firstOrNull;
    if (s == null) return (tr.scanWaitingPhone, Nz.muted);
    if (s.lockedNow) return (tr.scanPhoneInNazaha, Nz.greenInk);
    final info = StatusInfo.of(s.status);
    return info.red ? (info.label, Nz.red) : (tr.scanWaitingPhone, Nz.muted);
  }

  @override
  Widget build(BuildContext context) {
    final med = student['medical_note'] as String?;
    return Column(mainAxisSize: MainAxisSize.min, crossAxisAlignment: CrossAxisAlignment.stretch, children: [
      Row(children: [
        const Icon(Icons.check_circle_rounded, size: 40, color: Nz.green),
        const SizedBox(width: 14),
        Expanded(
          child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
            Text(student['full_name'] as String, style: const TextStyle(fontSize: 19, fontWeight: FontWeight.w700)),
            Text(
              [student['university_number'], student['faculty']].whereType<String>().join(' · '),
              style: const TextStyle(color: Nz.muted, fontSize: 13.5),
            ),
            AnimatedBuilder(
              animation: controller,
              builder: (_, __) {
                final (text, color) = _phone();
                return Text(text, style: TextStyle(color: color, fontSize: 13.5, fontWeight: FontWeight.w600));
              },
            ),
          ]),
        ),
      ]),
      if (student['new_phone'] == true) ...[const SizedBox(height: 12), const NewPhoneNotice()],
      if (student['seat_taken_by'] case final String other) ...[
        const SizedBox(height: 12),
        _Notice(icon: Icons.event_seat_outlined, text: tr.scanSeatTaken('${student['seat']}', other)),
      ],
      if (med != null) ...[const SizedBox(height: 12), MedicalNote(med)],
    ]);
  }
}

class NewPhoneNotice extends StatelessWidget {
  const NewPhoneNotice({super.key});

  @override
  Widget build(BuildContext context) => _Notice(icon: Icons.phonelink_setup_rounded, text: tr.scanNewPhone);
}

/// One amber line the proctor should read before the next student.
class _Notice extends StatelessWidget {
  final IconData icon;
  final String text;
  const _Notice({required this.icon, required this.text});

  @override
  Widget build(BuildContext context) => Row(children: [
        Icon(icon, size: 20, color: Nz.amber),
        const SizedBox(width: 8),
        Expanded(
          child: Text(
            text,
            style: const TextStyle(color: Nz.amber, fontSize: 13.5, fontWeight: FontWeight.w600),
          ),
        ),
      ]);
}

/// The same result after the six-digit code was typed instead of scanned.
Future<void> showScanResult(BuildContext context, ProctorController controller, Map<String, dynamic> student) =>
    showModalBottomSheet<void>(
      context: context,
      showDragHandle: true,
      builder: (_) => SafeArea(
        child: Padding(padding: const EdgeInsets.fromLTRB(20, 0, 20, 20), child: ScanResult(controller: controller, student: student)),
      ),
    );
