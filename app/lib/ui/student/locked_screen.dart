import 'dart:async';
import 'dart:math' as math;

import 'package:flutter/material.dart';
import 'package:flutter/services.dart';

import '../../core/server_clock.dart';
import '../../core/session_store.dart';
import '../../core/student_controller.dart';
import '../theme.dart';
import '../widgets.dart';

/// Exam lock screen: no back navigation, server-timed countdown.
class LockedScreen extends StatefulWidget {
  final StudentController controller;
  const LockedScreen({super.key, required this.controller});
  @override
  State<LockedScreen> createState() => _LockedScreenState();
}

class _LockedScreenState extends State<LockedScreen> with SingleTickerProviderStateMixin {
  Timer? _t;
  late final AnimationController _pulse =
      AnimationController(vsync: this, duration: const Duration(milliseconds: 2400))..repeat(reverse: true);

  @override
  void initState() {
    super.initState();
    SystemChrome.setEnabledSystemUIMode(SystemUiMode.immersiveSticky);
    _t = Timer.periodic(const Duration(seconds: 1), (_) {
      if (mounted) setState(() {});
    });
  }

  @override
  void dispose() {
    _t?.cancel();
    _pulse.dispose();
    SystemChrome.setEnabledSystemUIMode(SystemUiMode.edgeToEdge);
    super.dispose();
  }

  Future<void> _power() async {
    final c = widget.controller;
    if (c.powerRequested) {
      await c.requestPowerOff(true);
      return;
    }
    final ok = await confirm(context, 'طلب إطفاء الجهاز',
        'سيصل طلبك للمراقب. لا تطفئ الجهاز قبل الموافقة، وإلا يظهر عنده تنبيه أنك أطفأته بدون إذن.\nإذا شغّلته قبل نهاية الامتحان، افتح نزاهة فوراً.',
        ok: 'إرسال الطلب');
    if (ok) await c.requestPowerOff(false);
  }

  @override
  Widget build(BuildContext context) {
    final c = widget.controller;
    // Checked in and locked, but the proctor has not started the exam yet.
    final waiting = c.session?.status == 'preparing';
    final left = ServerClock.remaining(c.lockEndsAt);
    final totalMin = c.session?.durationMin ?? 0;
    final progress = totalMin > 0 ? (left.inSeconds / (totalMin * 60)).clamp(0.0, 1.0) : 1.0;
    final acc = SessionStore.instance.current?.account;
    final approved = c.session?.powerApproved == true;
    final endsAt = c.lockEndsAt;
    final endsText = endsAt == null || waiting
        ? null
        : 'ينتهي الساعة ${endsAt.hour % 12 == 0 ? 12 : endsAt.hour % 12}:${endsAt.minute.toString().padLeft(2, '0')} ${endsAt.hour < 12 ? 'ص' : 'م'}';

    return PopScope(
      canPop: false,
      child: AnnotatedRegion<SystemUiOverlayStyle>(
        value: SystemUiOverlayStyle.light,
        child: Scaffold(
          backgroundColor: const Color(0xFF070F24),
          body: Container(
            decoration: const BoxDecoration(
              gradient: RadialGradient(
                center: Alignment(0, -0.25),
                radius: 1.1,
                colors: [Color(0xFF14285A), Color(0xFF0B1636), Color(0xFF060C1E)],
                stops: [0, 0.55, 1],
              ),
            ),
            child: SafeArea(
              child: _FillOrScroll(
                child: Column(children: [
                  const SizedBox(height: 18),
                  Row(children: [
                    const NzLogo(size: 30),
                    const SizedBox(width: 10),
                    const Text('نزاهة', style: TextStyle(color: Colors.white, fontSize: 17, fontWeight: FontWeight.w700)),
                    const Spacer(),
                    _Chip(online: c.online),
                  ]),
                  const Spacer(flex: 2),
                  Text(c.lockTitle,
                      textAlign: TextAlign.center,
                      style: const TextStyle(color: Colors.white, fontSize: 22, fontWeight: FontWeight.w700, height: 1.3)),
                  if (totalMin > 0) ...[
                    const SizedBox(height: 6),
                    Text('مدة الامتحان $totalMin دقيقة',
                        style: TextStyle(color: Colors.white.withValues(alpha: 0.6), fontSize: 14)),
                  ],
                  const SizedBox(height: 34),
                  AnimatedBuilder(
                    animation: _pulse,
                    builder: (_, child) => Container(
                      decoration: BoxDecoration(shape: BoxShape.circle, boxShadow: [
                        BoxShadow(
                          color: Nz.green.withValues(alpha: 0.10 + 0.10 * _pulse.value),
                          blurRadius: 60 + 30 * _pulse.value,
                          spreadRadius: 4,
                        ),
                      ]),
                      child: child,
                    ),
                    child: SizedBox(
                      width: 260,
                      height: 260,
                      child: CustomPaint(
                        painter: _RingPainter(waiting ? 1.0 : progress),
                        child: Padding(
                          padding: const EdgeInsets.all(22),
                          child: FittedBox(
                            fit: BoxFit.scaleDown,
                            child: Column(mainAxisSize: MainAxisSize.min, children: [
                              const Icon(Icons.verified_user_rounded, color: Nz.green, size: 30),
                              const SizedBox(height: 8),
                              if (waiting) ...[
                                const Text('بانتظار البدء',
                                    style: TextStyle(color: Colors.white, fontSize: 30, fontWeight: FontWeight.w700, height: 1.2)),
                                const SizedBox(height: 8),
                                Text('يبدأ العداد عندما يبدأ المراقب الامتحان',
                                    style: TextStyle(color: Colors.white.withValues(alpha: 0.6), fontSize: 12.5)),
                              ] else ...[
                                Text(ServerClock.format(left),
                                    textDirection: TextDirection.ltr,
                                    style: const TextStyle(
                                        color: Colors.white,
                                        fontSize: 54,
                                        fontWeight: FontWeight.w700,
                                        height: 1.05,
                                        fontFeatures: [FontFeature.tabularFigures()])),
                                const SizedBox(height: 6),
                                Text('الوقت المتبقي', style: TextStyle(color: Colors.white.withValues(alpha: 0.6), fontSize: 13)),
                              ],
                            ]),
                          ),
                        ),
                      ),
                    ),
                  ),
                  const SizedBox(height: 30),
                  Text(
                      c.native.enforced
                          ? 'اطفِ الشاشة الآن من زر الجنب، وخلّيها مطفية لنهاية الامتحان.\nممنوع تفتح الجوال: أي فتح بيطلع فوراً عند المراقب'
                          : 'ارجع لنزاهة: خروجك تسجّل عند المراقب',
                      textAlign: TextAlign.center,
                      style: TextStyle(
                          color: c.native.enforced ? Colors.white.withValues(alpha: 0.85) : Nz.amber,
                          fontSize: 15,
                          fontWeight: FontWeight.w600)),
                  if (endsText != null) ...[
                    const SizedBox(height: 4),
                    Text(endsText, style: TextStyle(color: Colors.white.withValues(alpha: 0.6), fontSize: 13)),
                  ],
                  const Spacer(flex: 3),
                  if (approved)
                    const Padding(
                      padding: EdgeInsets.only(bottom: 10),
                      child: Text('وافق المراقب. يمكنك إطفاء الجهاز الآن',
                          style: TextStyle(color: Nz.green, fontWeight: FontWeight.w600)),
                    )
                  else if (c.powerRequested)
                    const Padding(
                      padding: EdgeInsets.only(bottom: 10),
                      child: Text('بانتظار موافقة المراقب...', style: TextStyle(color: Nz.amber, fontWeight: FontWeight.w600)),
                    ),
                  if (!approved)
                    TextButton(
                      onPressed: _power,
                      child: Text(c.powerRequested ? 'إلغاء طلب الإطفاء' : 'أريد إطفاء جهازي',
                          style: TextStyle(color: Colors.white.withValues(alpha: 0.6), fontSize: 13)),
                    ),
                  Text('${acc?.fullName ?? ''}${acc?.number != null ? ' · ${acc!.number}' : ''}',
                      style: TextStyle(color: Colors.white.withValues(alpha: 0.6), fontSize: 12)),
                  const SizedBox(height: 14),
                ]),
              ),
            ),
          ),
        ),
      ),
    );
  }
}

/// Fills the screen; on a small phone or with large text it scrolls instead of being cut off.
class _FillOrScroll extends StatelessWidget {
  final Widget child;
  const _FillOrScroll({required this.child});

  @override
  Widget build(BuildContext context) => LayoutBuilder(
        builder: (context, box) => SingleChildScrollView(
          physics: const ClampingScrollPhysics(),
          padding: const EdgeInsets.symmetric(horizontal: 28),
          child: ConstrainedBox(
            constraints: BoxConstraints(minHeight: box.maxHeight),
            child: IntrinsicHeight(child: child),
          ),
        ),
      );
}

class _Chip extends StatelessWidget {
  final bool online;
  const _Chip({required this.online});
  @override
  Widget build(BuildContext context) {
    final color = online ? Nz.green : Nz.amber;
    return Container(
      padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 5),
      decoration: BoxDecoration(
        color: color.withValues(alpha: 0.12),
        borderRadius: BorderRadius.circular(20),
        border: Border.all(color: color.withValues(alpha: 0.35)),
      ),
      child: Row(mainAxisSize: MainAxisSize.min, children: [
        Icon(Icons.circle, size: 7, color: color),
        const SizedBox(width: 6),
        Text(online ? 'مراقَب' : 'بلا إنترنت', style: TextStyle(color: color, fontSize: 12, fontWeight: FontWeight.w600)),
      ]),
    );
  }
}

class _RingPainter extends CustomPainter {
  final double progress;
  _RingPainter(this.progress);

  @override
  void paint(Canvas canvas, Size size) {
    final c = size.center(Offset.zero);
    final r = size.width / 2 - 8;
    final track = Paint()
      ..color = Colors.white.withValues(alpha: 0.08)
      ..style = PaintingStyle.stroke
      ..strokeWidth = 10;
    canvas.drawCircle(c, r, track);
    final arc = Paint()
      ..shader = const SweepGradient(
        startAngle: -math.pi / 2,
        endAngle: 3 * math.pi / 2,
        colors: [Color(0xFF2BD47A), Nz.green, Color(0xFF2BD47A)],
      ).createShader(Rect.fromCircle(center: c, radius: r))
      ..style = PaintingStyle.stroke
      ..strokeWidth = 10
      ..strokeCap = StrokeCap.round;
    canvas.drawArc(Rect.fromCircle(center: c, radius: r), -math.pi / 2, 2 * math.pi * progress, false, arc);
  }

  @override
  bool shouldRepaint(_RingPainter old) => old.progress != progress;
}
