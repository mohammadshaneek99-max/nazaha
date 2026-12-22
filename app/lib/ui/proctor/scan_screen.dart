import 'package:flutter/material.dart';
import 'package:mobile_scanner/mobile_scanner.dart';

import '../../core/proctor_controller.dart';
import '../theme.dart';
import '../widgets.dart';
import 'identity_gate.dart';
import 'sweep_screen.dart';

/// Returns to the camera after each student so a queue can be checked in quickly.
class ScanScreen extends StatefulWidget {
  final ProctorController controller;
  const ScanScreen({super.key, required this.controller});
  @override
  State<ScanScreen> createState() => _ScanScreenState();
}

class _ScanScreenState extends State<ScanScreen> {
  final _cam = MobileScannerController(detectionSpeed: DetectionSpeed.noDuplicates, formats: const [BarcodeFormat.qrCode]);
  bool _handling = false;

  @override
  void dispose() {
    _cam.dispose();
    super.dispose();
  }

  Future<void> _onDetect(BarcodeCapture cap) async {
    if (_handling) return;
    final raw = cap.barcodes.map((b) => b.rawValue).whereType<String>().firstWhere((v) => v.startsWith('NZ1.'), orElse: () => '');
    if (raw.isEmpty) return;
    _handling = true;
    await _cam.stop();
    try {
      final r = await widget.controller.checkin(raw);
      if (!mounted) return;
      await Navigator.of(context).push(MaterialPageRoute(builder: (_) => StudentFoundScreen(controller: widget.controller, student: r)));
    } catch (e) {
      if (mounted) showError(context, e);
      await Future.delayed(const Duration(milliseconds: 1200));
    } finally {
      _handling = false;
      if (mounted) await _cam.start();
    }
  }

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      appBar: AppBar(title: Text('تم المسح: ${widget.controller.students.length}')),
      body: Column(children: [
        Expanded(
          child: Stack(fit: StackFit.expand, children: [
            MobileScanner(controller: _cam, onDetect: _onDetect),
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
          child: const Text('وجّه الكاميرا نحو رمز QR على هاتف الطالب', textAlign: TextAlign.center, style: TextStyle(color: Nz.muted)),
        ),
      ]),
    );
  }
}

class StudentFoundScreen extends StatefulWidget {
  final ProctorController controller;
  final Map<String, dynamic> student;
  const StudentFoundScreen({super.key, required this.controller, required this.student});
  @override
  State<StudentFoundScreen> createState() => _StudentFoundScreenState();
}

class _StudentFoundScreenState extends State<StudentFoundScreen> {
  late final _seat = TextEditingController(text: widget.student['seat'] as String?);
  late bool _identityOk = widget.student['identity_ok'] == true;
  bool _confirming = false;
  bool _going = false;

  String get _accountId => widget.student['account_id'] as String;

  @override
  void dispose() {
    _seat.dispose();
    super.dispose();
  }

  Future<bool> _confirm({required bool match}) async {
    setState(() => _confirming = true);
    try {
      await widget.controller.confirmIdentity(_accountId, match: match);
      return true;
    } catch (e) {
      if (mounted) showError(context, e);
      return false;
    } finally {
      if (mounted) setState(() => _confirming = false);
    }
  }

  Future<void> _match() async {
    if (await _confirm(match: true) && mounted) setState(() => _identityOk = true);
  }

  Future<void> _mismatch() async {
    final sure = await confirm(
      context,
      'مش نفس الشخص؟',
      'رح يتسجّل تنبيه أحمر باسم الطالب بمحضر الامتحان. ما تخلّيه يبلّش قبل ما تراجع المسؤول.',
      ok: 'سجّل',
      danger: true,
    );
    if (!sure || !mounted) return;
    if (await _confirm(match: false) && mounted) Navigator.of(context).pop();
  }

  /// Leaving is possible, for example when the connection drops, but never by accident.
  Future<void> _leaveUnchecked(bool didPop, Object? _) async {
    if (didPop) return;
    final sure = await confirm(
      context,
      'ما أكدت هويته',
      'إذا طلعت هلأ، رح يضل مكتوب جنب اسمه «الهوية مش مؤكدة» لحد ما تأكدها من القائمة.',
      ok: 'اطلع',
    );
    if (sure && mounted) Navigator.of(context).pop();
  }

  Future<void> _next() async {
    if (_going) return;
    _going = true;
    final seat = _seat.text.trim();
    if (seat.isNotEmpty && seat != widget.student['seat']) {
      try {
        await widget.controller.setSeat(_accountId, seat);
      } catch (_) {}
    }
    if (!mounted) return;
    Navigator.of(context).pushReplacement(MaterialPageRoute(
      builder: (_) => SweepScreen(
        controller: widget.controller,
        accountId: _accountId,
        name: widget.student['full_name'] as String,
        seat: seat.isEmpty ? null : seat,
      ),
    ));
  }

  @override
  Widget build(BuildContext context) {
    final s = widget.student;
    final med = s['medical_note'] as String?;
    return PopScope(
      canPop: _identityOk,
      onPopInvokedWithResult: _leaveUnchecked,
      child: Scaffold(
      appBar: AppBar(title: Text(widget.controller.session?.title ?? '')),
      body: SafeArea(
        child: Padding(
          padding: const EdgeInsets.all(24),
          child: Column(children: [
            const Spacer(),
            // Green only once the face is confirmed: a scanned code alone proves nothing.
            Icon(
              _identityOk ? Icons.check_circle_outline : Icons.badge_outlined,
              size: 72,
              color: _identityOk ? Nz.green : Nz.amber,
            ),
            const SizedBox(height: 16),
            Text(s['full_name'] as String, textAlign: TextAlign.center, style: const TextStyle(fontSize: 24, fontWeight: FontWeight.w700)),
            const SizedBox(height: 6),
            Text('${s['university_number']}${s['faculty'] != null ? ' · ${s['faculty']}' : ''}',
                style: const TextStyle(color: Nz.muted)),
            const SizedBox(height: 14),
            // Live confirmation that the student's phone actually locked (polled every 3 s).
            AnimatedBuilder(
              animation: widget.controller,
              builder: (_, __) {
                HallStudent? st;
                for (final x in widget.controller.students) {
                  if (x.accountId == _accountId) st = x;
                }
                final locked = st?.lockedNow == true;
                final failed = st != null && StatusInfo.of(st.status).red;
                final color = locked ? Nz.green : failed ? Nz.red : Nz.amber;
                final text = locked
                    ? 'جواله داخل نزاهة ✓'
                    : failed
                        ? StatusInfo.of(st.status).label
                        : 'بانتظار جواله…';
                return Container(
                  padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 8),
                  decoration: BoxDecoration(
                    color: color.withValues(alpha: 0.10),
                    borderRadius: BorderRadius.circular(20),
                    border: Border.all(color: color.withValues(alpha: 0.45)),
                  ),
                  child: Row(mainAxisSize: MainAxisSize.min, children: [
                    Icon(locked ? Icons.verified_user_rounded : failed ? Icons.error_outline_rounded : Icons.hourglass_top_rounded,
                        size: 18, color: color),
                    const SizedBox(width: 6),
                    Text(text, style: TextStyle(color: color, fontWeight: FontWeight.w600)),
                  ]),
                );
              },
            ),
            const SizedBox(height: 20),
            SizedBox(
              width: 160,
              child: TextField(
                controller: _seat,
                textAlign: TextAlign.center,
                decoration: const InputDecoration(labelText: 'المقعد'),
              ),
            ),
            if (med != null) ...[
              const SizedBox(height: 16),
              MedicalNote(med),
            ],
            const Spacer(),
            if (_identityOk) ...[
              PrimaryButton('افحص', onPressed: _next),
              const SizedBox(height: 8),
              TextButton(
                onPressed: () async {
                  try {
                    await widget.controller.sweep(_accountId, 'skipped', {});
                  } catch (e) {
                    if (context.mounted) showError(context, e);
                    return;
                  }
                  if (context.mounted) Navigator.of(context).pop();
                },
                child: const Text('تخطي الفحص', style: TextStyle(color: Nz.muted)),
              ),
            ] else
              IdentityGate(
                newPhone: s['new_phone'] == true,
                busy: _confirming,
                onMatch: _match,
                onMismatch: _mismatch,
              ),
          ]),
        ),
      ),
      ),
    );
  }
}
