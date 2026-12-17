import 'dart:async';

import 'package:flutter/material.dart';
import 'package:qr_flutter/qr_flutter.dart';

import '../../core/qr_token.dart';
import '../../core/server_clock.dart';
import '../../core/session_store.dart';
import '../../core/student_controller.dart';
import '../../main.dart';
import '../shared/app_menu.dart';
import '../theme.dart';
import '../widgets.dart';
import 'locked_screen.dart';

/// الشاشة الرئيسية للطالب: رمز QR فقط.
class StudentHome extends StatefulWidget {
  const StudentHome({super.key});
  @override
  State<StudentHome> createState() => _StudentHomeState();
}

class _StudentHomeState extends State<StudentHome> with WidgetsBindingObserver {
  late final StudentController _c = StudentController(onSignedOut: signOutToLogin);
  late final QrToken _qr;
  Timer? _ui;
  bool _showManual = false;

  @override
  void initState() {
    super.initState();
    final s = SessionStore.instance.current!;
    _qr = QrToken(s.deviceId, s.qrSecret);
    WidgetsBinding.instance.addObserver(this);
    _c.addListener(_onChange);
    _c.start();
    _ui = Timer.periodic(const Duration(seconds: 1), (_) {
      if (mounted) setState(() {});
    });
  }

  @override
  void dispose() {
    WidgetsBinding.instance.removeObserver(this);
    _ui?.cancel();
    _c.removeListener(_onChange);
    _c.dispose();
    super.dispose();
  }

  @override
  void didChangeAppLifecycleState(AppLifecycleState state) {
    if (state == AppLifecycleState.resumed) {
      _c.start();
    } else if (state == AppLifecycleState.paused) {
      _c.pauseLight();
    }
  }

  void _onChange() {
    if (mounted) setState(() {});
  }

  @override
  Widget build(BuildContext context) {
    if (_c.phase == StudentPhase.locked) {
      return LockedScreen(controller: _c);
    }
    final acc = SessionStore.instance.current!.account;
    final sess = _c.session;
    final checked = _c.phase == StudentPhase.checkedIn;

    return Scaffold(
      appBar: AppBar(title: const NzBrand(), automaticallyImplyLeading: false, actions: [
        Builder(builder: (c) => IconButton(icon: const Icon(Icons.menu), onPressed: () => Scaffold.of(c).openEndDrawer())),
      ]),
      endDrawer: const AppMenu(),
      body: SafeArea(
        child: RefreshIndicator(
          onRefresh: _c.refreshNow,
          child: ListView(padding: const EdgeInsets.fromLTRB(24, 32, 24, 24), children: [
            Center(
              child: GestureDetector(
                onLongPress: () => setState(() => _showManual = !_showManual),
                child: Container(
                  padding: const EdgeInsets.all(16),
                  decoration: BoxDecoration(
                    border: Border.all(color: checked ? Nz.green : Nz.border, width: checked ? 2 : 1),
                    borderRadius: BorderRadius.circular(12),
                  ),
                  child: QrImageView(
                    data: _qr.qrPayload(),
                    size: 230,
                    gapless: true,
                    errorCorrectionLevel: QrErrorCorrectLevel.M,
                    eyeStyle: const QrEyeStyle(eyeShape: QrEyeShape.square, color: Nz.ink),
                    dataModuleStyle: const QrDataModuleStyle(dataModuleShape: QrDataModuleShape.square, color: Nz.ink),
                  ),
                ),
              ),
            ),
            const SizedBox(height: 24),
            Text(acc.fullName, textAlign: TextAlign.center, style: const TextStyle(fontSize: 22, fontWeight: FontWeight.w700)),
            const SizedBox(height: 4),
            Text(acc.number ?? '', textAlign: TextAlign.center, style: const TextStyle(fontSize: 16, color: Nz.muted, letterSpacing: 1)),
            const SizedBox(height: 14),
            Row(mainAxisAlignment: MainAxisAlignment.center, children: [
              SizedBox(
                width: 14, height: 14,
                child: CircularProgressIndicator(value: _qr.secondsLeft / QrToken.stepSeconds, strokeWidth: 2, color: Nz.muted, backgroundColor: Nz.border),
              ),
              const SizedBox(width: 8),
              const Text('يتجدد الرمز تلقائياً', style: TextStyle(color: Nz.muted, fontSize: 13)),
            ]),
            if (_showManual) ...[
              const SizedBox(height: 20),
              Text('الرمز اليدوي', textAlign: TextAlign.center, style: const TextStyle(color: Nz.muted, fontSize: 13)),
              Text(_qr.manualCode(), textAlign: TextAlign.center,
                  style: const TextStyle(fontSize: 30, fontWeight: FontWeight.w700, letterSpacing: 6, color: Nz.navy)),
            ],
            const SizedBox(height: 36),
            if (checked && sess != null)
              _StatusLine(icon: Icons.check_circle_outline, color: Nz.green,
                  text: 'تم المسح${sess.seat != null ? ' · المقعد ${sess.seat}' : ''} — بانتظار بدء الامتحان')
            else if (_c.phase == StudentPhase.ended)
              const _StatusLine(icon: Icons.task_alt, color: Nz.muted, text: 'انتهى الامتحان. تم فتح الجهاز')
            else if (!_c.online)
              const _StatusLine(icon: Icons.wifi_off, color: Nz.amber, text: 'بلا إنترنت — المراقبة تعمل عبر البلوتوث'),
            if (!ServerClock.synced && _c.online)
              const _StatusLine(icon: Icons.schedule, color: Nz.muted, text: 'جارٍ مزامنة الوقت...'),
          ]),
        ),
      ),
    );
  }
}

class _StatusLine extends StatelessWidget {
  final IconData icon;
  final Color color;
  final String text;
  const _StatusLine({required this.icon, required this.color, required this.text});

  @override
  Widget build(BuildContext context) {
    return Row(mainAxisAlignment: MainAxisAlignment.center, children: [
      Icon(icon, size: 18, color: color),
      const SizedBox(width: 6),
      Flexible(child: Text(text, style: TextStyle(color: color, fontSize: 13.5))),
    ]);
  }
}
