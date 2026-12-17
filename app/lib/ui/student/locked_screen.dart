import 'dart:async';

import 'package:flutter/material.dart';
import 'package:flutter/services.dart';

import '../../core/server_clock.dart';
import '../../core/session_store.dart';
import '../../core/student_controller.dart';
import '../theme.dart';
import '../widgets.dart';

/// شاشة الحجز: قفل، اسم المادة، العداد. لا رجوع ولا تنقل.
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
        'سيصل طلبك للمراقب. لا تطفئ الجهاز قبل الموافقة، وإلا يُسجّل كمخالفة.\nعند تشغيله قبل نهاية الامتحان سيبقى مقفولاً.',
        ok: 'إرسال الطلب');
    if (ok) await c.requestPowerOff(false);
  }

  @override
  Widget build(BuildContext context) {
    final c = widget.controller;
    final left = ServerClock.remaining(c.lockEndsAt);
    final acc = SessionStore.instance.current?.account;
    final approved = c.session?.powerApproved == true;

    return PopScope(
      canPop: false,
      child: Scaffold(
        body: SafeArea(
          child: Padding(
            padding: const EdgeInsets.symmetric(horizontal: 24),
            child: Column(children: [
              const Spacer(flex: 3),
              const Icon(Icons.lock_outline, size: 64, color: Nz.navy),
              const SizedBox(height: 20),
              Text(c.lockTitle, textAlign: TextAlign.center, style: const TextStyle(fontSize: 22, fontWeight: FontWeight.w700)),
              const SizedBox(height: 18),
              Text(ServerClock.format(left),
                  textDirection: TextDirection.ltr,
                  style: const TextStyle(fontSize: 64, fontWeight: FontWeight.w700, color: Nz.navy, height: 1.1,
                      fontFeatures: [FontFeature.tabularFigures()])),
              const SizedBox(height: 10),
              const Text('يُفتح الجهاز عند انتهاء الامتحان', style: TextStyle(color: Nz.muted)),
              const Spacer(flex: 3),
              if (approved)
                const Padding(
                  padding: EdgeInsets.only(bottom: 12),
                  child: Text('وافق المراقب. يمكنك إطفاء الجهاز الآن', style: TextStyle(color: Nz.green, fontWeight: FontWeight.w600)),
                )
              else if (c.powerRequested)
                const Padding(
                  padding: EdgeInsets.only(bottom: 12),
                  child: Text('بانتظار موافقة المراقب...', style: TextStyle(color: Nz.amber, fontWeight: FontWeight.w600)),
                ),
              if (!approved)
                TextButton(
                  onPressed: _power,
                  child: Text(c.powerRequested ? 'إلغاء طلب الإطفاء' : 'أريد إطفاء جهازي',
                      style: const TextStyle(color: Nz.muted, fontSize: 13)),
                ),
              Text('${acc?.fullName ?? ''} · ${acc?.number ?? ''}', style: const TextStyle(color: Nz.gray, fontSize: 12)),
              const SizedBox(height: 16),
            ]),
          ),
        ),
      ),
    );
  }
}
