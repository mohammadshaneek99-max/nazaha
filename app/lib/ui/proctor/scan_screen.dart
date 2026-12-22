import 'dart:async';

import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:mobile_scanner/mobile_scanner.dart';

import '../../core/api.dart';
import '../../core/proctor_controller.dart';
import '../theme.dart';
import '../widgets.dart';

/// Checks a queue of students in without a single tap: the camera stays open and the name of the
/// last student appears under it.
class ScanScreen extends StatefulWidget {
  final ProctorController controller;
  const ScanScreen({super.key, required this.controller});
  @override
  State<ScanScreen> createState() => _ScanScreenState();
}

class _ScanScreenState extends State<ScanScreen> {
  final _cam = MobileScannerController(
    // Repeats are filtered by ScanGate. The camera's own filter would also swallow the next student
    // when his code is first seen while the previous one is still being sent.
    detectionSpeed: DetectionSpeed.normal,
    detectionTimeoutMs: 300,
    formats: const [BarcodeFormat.qrCode]);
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
    final raw = cap.barcodes.map((b) => b.rawValue).whereType<String>().firstWhere((v) => v.startsWith('NZ1.'), orElse: () => '');
    if (raw.isEmpty || !_gate.enter(raw)) return;
    setState(() => _sending = true);
    try {
      final r = await widget.controller.checkin(raw);
      unawaited(HapticFeedback.mediumImpact());
      if (mounted) {
        setState(() {
          _last = r;
          _error = null;
        });
      }
      _gate.leave(done: true);
    } catch (e) {
      // Replaces the previous student's green mark, so nobody walks in under it.
      unawaited(HapticFeedback.vibrate());
      if (mounted) setState(() => _error = e is ApiError ? e.message : 'ما زبط المسح، جرّب مرة ثانية');
      await Future<void>.delayed(const Duration(milliseconds: 800));
      _gate.leave(done: false);
    } finally {
      if (mounted) setState(() => _sending = false);
    }
  }

  @override
  Widget build(BuildContext context) => ScanLayout(
        controller: widget.controller,
        camera: MobileScanner(controller: _cam, onDetect: _onDetect),
        last: _last,
        error: _error,
        sending: _sending,
      );
}

/// Decides which codes reach the server. The code on a phone changes every few seconds, so the
/// phone itself is remembered: a student who lingers in front of the camera is checked in once.
class ScanGate {
  static const _repeat = Duration(seconds: 15);

  final DateTime Function() _now;
  ScanGate({DateTime Function()? clock}) : _now = clock ?? DateTime.now;

  final Map<String, DateTime> _done = {};
  String? _current;

  /// [raw] is `NZ1.<device>.<step>.<signature>`.
  bool enter(String raw) {
    if (_current != null) return false;
    final parts = raw.split('.');
    final device = parts.length > 1 ? parts[1] : raw;
    final at = _done[device];
    if (at != null && _now().difference(at) < _repeat) return false;
    _current = device;
    return true;
  }

  void leave({required bool done}) {
    final device = _current;
    if (done && device != null) _done[device] = _now();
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

  @override
  Widget build(BuildContext context) {
    final l = last;
    return Scaffold(
      appBar: AppBar(
        title: AnimatedBuilder(animation: controller, builder: (_, __) => Text('تم المسح: ${controller.students.length}')),
      ),
      body: Column(children: [
        Expanded(
          child: Stack(fit: StackFit.expand, children: [
            camera,
            Center(
              child: Container(
                width: 240, height: 240,
                decoration: BoxDecoration(border: Border.all(color: Colors.white, width: 2), borderRadius: BorderRadius.circular(16)),
              ),
            ),
          ]),
        ),
        Container(
          color: Colors.white,
          width: double.infinity,
          padding: const EdgeInsets.all(20),
          child: SafeArea(
            top: false,
            child: sending
                ? const Text('جارٍ التسجيل… خلّيه واقف', textAlign: TextAlign.center, style: TextStyle(color: Nz.muted, fontWeight: FontWeight.w600))
                : error != null
                ? Row(children: [
                    const Icon(Icons.cancel_rounded, size: 40, color: Nz.red),
                    const SizedBox(width: 14),
                    Expanded(
                      child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
                        const Text('ما انمسح', style: TextStyle(fontSize: 19, fontWeight: FontWeight.w700, color: Nz.red)),
                        Text(error!, style: const TextStyle(color: Nz.muted, fontSize: 13.5)),
                      ]),
                    ),
                  ])
                : l == null
                ? const Text('وجّه الكاميرا على كود الطالب', textAlign: TextAlign.center, style: TextStyle(color: Nz.muted))
                : ScanResult(key: ValueKey(l['account_id']), controller: controller, student: l),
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

  HallStudent? get _live {
    for (final s in controller.students) {
      if (s.accountId == student['account_id']) return s;
    }
    return null;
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
            // Confirms that the phone itself entered exam mode (the hall list is polled).
            AnimatedBuilder(
              animation: controller,
              builder: (_, __) {
                final s = _live;
                final locked = s?.lockedNow == true;
                final red = s != null && StatusInfo.of(s.status).red;
                return Text(
                  locked ? 'جواله داخل نزاهة' : red ? StatusInfo.of(s.status).label : 'بانتظار جواله…',
                  style: TextStyle(color: locked ? Nz.green : red ? Nz.red : Nz.muted, fontSize: 13.5, fontWeight: FontWeight.w600),
                );
              },
            ),
          ]),
        ),
      ]),
      if (student['new_phone'] == true) ...[const SizedBox(height: 12), const NewPhoneNotice()],
      if (med != null) ...[const SizedBox(height: 12), MedicalNote(med)],
    ]);
  }
}

class NewPhoneNotice extends StatelessWidget {
  const NewPhoneNotice({super.key});

  @override
  Widget build(BuildContext context) => const Row(children: [
        Icon(Icons.phonelink_setup_rounded, size: 20, color: Nz.amber),
        SizedBox(width: 8),
        Expanded(
          child: Text(
            'جوال جديد: دخل على حسابه منه قبل أقل من 3 أيام',
            style: TextStyle(color: Nz.amber, fontSize: 13.5, fontWeight: FontWeight.w600),
          ),
        ),
      ]);
}

/// Same result after typing the six-digit code instead of scanning.
Future<void> showScanResult(BuildContext context, ProctorController controller, Map<String, dynamic> student) =>
    showModalBottomSheet<void>(
      context: context,
      showDragHandle: true,
      builder: (_) => SafeArea(
        child: Padding(padding: const EdgeInsets.fromLTRB(20, 0, 20, 20), child: ScanResult(controller: controller, student: student)),
      ),
    );
