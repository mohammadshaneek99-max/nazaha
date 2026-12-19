import 'dart:async';

import 'package:flutter/material.dart';
import 'package:flutter/services.dart';

import '../../core/server_clock.dart';
import '../../core/session_store.dart';
import '../../core/student_controller.dart';
import '../theme.dart';
import '../widgets.dart';

/// شاشة الامتحان عند الطالب: عدّاد كبير بخط Anton، لا رجوع ولا تنقل.
class LockedScreen extends StatefulWidget {
  final StudentController controller;
  const LockedScreen({super.key, required this.controller});
  @override
  State<LockedScreen> createState() => _LockedScreenState();
}

class _LockedScreenState extends State<LockedScreen> {
  Timer? _t;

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
        'سيصل طلبك للمراقب. لا تطفئ الجهاز قبل الموافقة، وإلا يُسجّل كمخالفة.\nإذا شغّلته قبل نهاية الامتحان، افتح نزاهة فوراً.',
        ok: 'إرسال الطلب');
    if (ok) await c.requestPowerOff(false);
  }

  @override
  Widget build(BuildContext context) {
    final c = widget.controller;
    // انمسح الطالب والجوال مقفول، بس الدكتور لسا ما كبس «ابدأ الامتحان»
    final waiting = c.session?.status == 'preparing';
    final left = ServerClock.remaining(c.lockEndsAt);
    final totalMin = c.session?.durationMin ?? 0;
    final total = totalMin > 0 ? Duration(minutes: totalMin) : null;
    final progress = total == null || total.inSeconds == 0
        ? 1.0
        : (left.inSeconds / total.inSeconds).clamp(0.0, 1.0);
    final acc = SessionStore.instance.current?.account;
    final approved = c.session?.powerApproved == true;
    final endsAt = c.lockEndsAt;
    final endsText = endsAt == null || waiting
        ? null
        : 'ينتهي الساعة ${endsAt.hour % 12 == 0 ? 12 : endsAt.hour % 12}:${endsAt.minute.toString().padLeft(2, '0')} ${endsAt.hour < 12 ? 'ص' : 'م'}';

    return PopScope(
      canPop: false,
      child: AnnotatedRegion<SystemUiOverlayStyle>(
        value: SystemUiOverlayStyle.dark,
        child: Scaffold(
          body: SafeArea(
            child: Padding(
              padding: const EdgeInsets.symmetric(horizontal: 24),
              child: Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
                const SizedBox(height: 16),
                Row(children: [
                  Text('نزاهة', style: Nz.heading(20)),
                  const Spacer(),
                  _Chip(online: c.online),
                ]),
                const SizedBox(height: 16),
                const Divider(),
                const Spacer(flex: 2),
                Text(c.lockTitle, style: Nz.heading(24)),
                if (totalMin > 0) ...[
                  const SizedBox(height: 4),
                  Text('مدة الامتحان $totalMin دقيقة', style: const TextStyle(color: Nz.muted, fontSize: 14)),
                ],
                const SizedBox(height: 28),
                if (waiting) ...[
                  Text('بانتظار البدء', style: Nz.heading(46)),
                  const SizedBox(height: 8),
                  const Text('يبدأ العداد عندما يبدأ المراقب الامتحان', style: TextStyle(color: Nz.muted, fontSize: 14)),
                ] else ...[
                  // رقم العدّاد لحاله بخط Anton، من اليسار لليمين
                  Align(
                    alignment: AlignmentDirectional.centerStart,
                    child: FittedBox(
                      fit: BoxFit.scaleDown,
                      child: Text(ServerClock.format(left), textDirection: TextDirection.ltr, style: Nz.display(120)),
                    ),
                  ),
                  const SizedBox(height: 10),
                  Row(children: [
                    const Text('الوقت المتبقي', style: TextStyle(color: Nz.muted, fontSize: 14)),
                    const Spacer(),
                    if (endsText != null) Text(endsText, style: const TextStyle(color: Nz.muted, fontSize: 14)),
                  ]),
                  const SizedBox(height: 14),
                  ClipRect(
                    child: LinearProgressIndicator(value: progress, minHeight: 2, color: Nz.ink, backgroundColor: Nz.border),
                  ),
                ],
                const SizedBox(height: 32),
                Text(c.native.enforced ? 'اطفِ الشاشة الآن من زر الجنب، وخلّي الجوال مطفي لنهاية الامتحان.\nممنوع تفتح الجوال: أي فتح بيتسجّل غش عند المراقب' : 'ارجع لنزاهة: خروجك تسجّل عند المراقب',
                    style: TextStyle(
                        color: c.native.enforced ? Nz.ink : Nz.amber, fontSize: 16, fontWeight: FontWeight.w500, height: 1.6)),
                const Spacer(flex: 3),
                const Divider(),
                if (approved)
                  const Padding(
                    padding: EdgeInsets.only(top: 12),
                    child: Text('وافق المراقب. يمكنك إطفاء الجهاز الآن', style: TextStyle(fontWeight: FontWeight.w500)),
                  )
                else if (c.powerRequested)
                  const Padding(
                    padding: EdgeInsets.only(top: 12),
                    child: Text('بانتظار موافقة المراقب...', style: TextStyle(color: Nz.amber, fontWeight: FontWeight.w500)),
                  ),
                Row(children: [
                  Expanded(
                    child: Text('${acc?.fullName ?? ''}${acc?.number != null ? ' · ${acc!.number}' : ''}',
                        overflow: TextOverflow.ellipsis, style: const TextStyle(color: Nz.muted, fontSize: 13)),
                  ),
                  if (!approved)
                    TextButton(
                      onPressed: _power,
                      child: Text(c.powerRequested ? 'إلغاء طلب الإطفاء' : 'أريد إطفاء جهازي',
                          style: const TextStyle(color: Nz.muted, fontSize: 13, decoration: TextDecoration.underline)),
                    ),
                ]),
                const SizedBox(height: 8),
              ]),
            ),
          ),
        ),
      ),
    );
  }
}

class _Chip extends StatelessWidget {
  final bool online;
  const _Chip({required this.online});
  @override
  Widget build(BuildContext context) {
    final color = online ? Nz.ink : Nz.amber;
    return Row(mainAxisSize: MainAxisSize.min, children: [
      Icon(Icons.circle, size: 7, color: online ? Nz.ink : Nz.accent),
      const SizedBox(width: 6),
      Text(online ? 'مراقَب' : 'بلا إنترنت', style: TextStyle(color: color, fontSize: 13)),
    ]);
  }
}
