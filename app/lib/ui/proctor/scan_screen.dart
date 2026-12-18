import 'package:flutter/material.dart';
import 'package:mobile_scanner/mobile_scanner.dart';

import '../../core/proctor_controller.dart';
import '../theme.dart';
import '../widgets.dart';
import 'sweep_screen.dart';

/// مسح رمز QR للطالب. بعد كل طالب يعود تلقائياً لاستقبال الطالب التالي.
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

/// نتيجة المسح: اسم الطالب ورقمه ومقعده، ثم «افحص».
class StudentFoundScreen extends StatefulWidget {
  final ProctorController controller;
  final Map<String, dynamic> student;
  const StudentFoundScreen({super.key, required this.controller, required this.student});
  @override
  State<StudentFoundScreen> createState() => _StudentFoundScreenState();
}

class _StudentFoundScreenState extends State<StudentFoundScreen> {
  late final _seat = TextEditingController(text: widget.student['seat'] as String?);

  Future<void> _next() async {
    final seat = _seat.text.trim();
    if (seat.isNotEmpty && seat != widget.student['seat']) {
      try {
        await widget.controller.setSeat(widget.student['account_id'] as String, seat);
      } catch (_) {}
    }
    if (!mounted) return;
    Navigator.of(context).pushReplacement(MaterialPageRoute(
      builder: (_) => SweepScreen(
        controller: widget.controller,
        accountId: widget.student['account_id'] as String,
        name: widget.student['full_name'] as String,
        seat: seat.isEmpty ? null : seat,
      ),
    ));
  }

  @override
  Widget build(BuildContext context) {
    final s = widget.student;
    final med = s['medical_note'] as String?;
    return Scaffold(
      appBar: AppBar(title: Text(widget.controller.session?.title ?? '')),
      body: SafeArea(
        child: Padding(
          padding: const EdgeInsets.all(24),
          child: Column(children: [
            const Spacer(),
            const Icon(Icons.check_circle_outline, size: 72, color: Nz.green),
            const SizedBox(height: 16),
            Text(s['full_name'] as String, textAlign: TextAlign.center, style: const TextStyle(fontSize: 24, fontWeight: FontWeight.w700)),
            const SizedBox(height: 6),
            Text('${s['university_number']}${s['faculty'] != null ? ' · ${s['faculty']}' : ''}',
                style: const TextStyle(color: Nz.muted)),
            const SizedBox(height: 14),
            // تأكيد مباشر: هل جوال الطالب انقفل فعلاً؟ (بيتحدث كل 3 ثواني)
            AnimatedBuilder(
              animation: widget.controller,
              builder: (_, __) {
                HallStudent? st;
                for (final x in widget.controller.students) {
                  if (x.accountId == s['account_id']) st = x;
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
                    Icon(locked ? Icons.lock_rounded : failed ? Icons.lock_open_rounded : Icons.hourglass_top_rounded,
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
              Container(
                padding: const EdgeInsets.all(12),
                decoration: BoxDecoration(border: Border.all(color: Nz.amber), borderRadius: BorderRadius.circular(8)),
                child: Row(mainAxisSize: MainAxisSize.min, children: [
                  const Icon(Icons.medical_information_outlined, color: Nz.amber, size: 20),
                  const SizedBox(width: 8),
                  Flexible(child: Text('استثناء طبي: $med', style: const TextStyle(color: Nz.amber))),
                ]),
              ),
            ],
            const Spacer(),
            PrimaryButton('افحص', onPressed: _next),
            const SizedBox(height: 8),
            TextButton(
              onPressed: () async {
                await widget.controller.sweep(s['account_id'] as String, 'skipped', {});
                if (context.mounted) Navigator.of(context).pop();
              },
              child: const Text('تخطي الفحص', style: TextStyle(color: Nz.muted)),
            ),
          ]),
        ),
      ),
    );
  }
}
