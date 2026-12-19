import 'dart:async';

import 'package:flutter/material.dart';
import 'package:flutter/services.dart';

import '../../core/proctor_controller.dart';
import '../../core/server_clock.dart';
import '../theme.dart';
import '../widgets.dart';

/// أثناء الامتحان: العدّاد + قائمة الطلاب (الحالات الحمراء أولاً). الضغط على طالب يفتح القرار.
class LiveView extends StatefulWidget {
  final ProctorController controller;
  const LiveView({super.key, required this.controller});
  @override
  State<LiveView> createState() => _LiveViewState();
}

class _LiveViewState extends State<LiveView> {
  Timer? _t;
  int _lastRed = 0;

  @override
  void initState() {
    super.initState();
    _t = Timer.periodic(const Duration(seconds: 1), (_) {
      if (mounted) setState(() {});
    });
  }

  @override
  void dispose() {
    _t?.cancel();
    super.dispose();
  }

  bool _deciding = false;

  Future<void> _open(HallStudent s) async {
    if (_deciding) return;
    final info = StatusInfo.of(s.status);
    final isPower = s.status == 'power_requested';
    // «لم يُرصد بالبلوتوث» برتقالي بس بيحتاج قرار: المراقب بيتأكد بعينه وبيقبل أو بيسجّل مخالفة
    final actionable = info.red || isPower || s.status == 'unseen' || s.status == 'asleep_check';
    final decision = await showModalBottomSheet<String>(
      context: context,
      builder: (c) => SafeArea(
        child: Padding(
          padding: const EdgeInsets.fromLTRB(24, 12, 24, 16),
          child: Column(mainAxisSize: MainAxisSize.min, crossAxisAlignment: CrossAxisAlignment.stretch, children: [
            Center(child: Container(width: 36, height: 4, decoration: BoxDecoration(color: Nz.border, borderRadius: BorderRadius.circular(2)))),
            const SizedBox(height: 16),
            Text(s.fullName, style: const TextStyle(fontSize: 20, fontWeight: FontWeight.w300)),
            const SizedBox(height: 4),
            Text([if (s.seat != null) 'المقعد ${s.seat}', s.number ?? '', if (s.battery != null) 'البطارية ${s.battery}٪'].join(' · '),
                style: const TextStyle(color: Nz.muted)),
            const SizedBox(height: 10),
            Row(children: [
              Icon(Icons.circle, size: 10, color: info.color),
              const SizedBox(width: 8),
              Text(info.label, style: TextStyle(color: info.color, fontWeight: FontWeight.w500)),
            ]),
            if (s.medicalNote != null) ...[
              const SizedBox(height: 10),
              MedicalNote(s.medicalNote!),
            ],
            const SizedBox(height: 20),
            if (s.status != 'finished' && s.status != 'no_device') ...[
              SecondaryButton('إخراجه من الامتحان', icon: Icons.logout_rounded, onPressed: () => Navigator.pop(c, 'release')),
              const SizedBox(height: 8),
            ],
            if (isPower) ...[
              PrimaryButton('موافقة على الإطفاء', onPressed: () => Navigator.pop(c, 'approve_power')),
              const SizedBox(height: 8),
              SecondaryButton('رفض', onPressed: () => Navigator.pop(c, 'deny_power')),
            ] else if (actionable) ...[
              PrimaryButton('قبول العذر', onPressed: () => Navigator.pop(c, 'excuse')),
              const SizedBox(height: 8),
              SecondaryButton('إعادة التفعيل', onPressed: () => Navigator.pop(c, 'reactivate')),
              const SizedBox(height: 8),
              if (s.status != 'violation') SecondaryButton('تسجيل مخالفة', color: Nz.red, onPressed: () => Navigator.pop(c, 'violation')),
              if (s.status == 'violation') SecondaryButton('إلغاء المخالفة', onPressed: () => Navigator.pop(c, 'clear_violation')),
            ] else ...[
              SecondaryButton('تسجيل مخالفة', color: Nz.red, onPressed: () => Navigator.pop(c, 'violation')),
            ],
          ]),
        ),
      ),
    );
    if (decision == null || !mounted) return;
    if (decision == 'release') {
      final ok = await confirm(context, 'إخراج من الامتحان', 'ستتوقف مراقبة جوال ${s.fullName} الآن ويخرج من الامتحان.', ok: 'إخراج');
      if (!ok) return;
    }
    if (decision == 'violation') {
      if (!mounted) return;
      final ok = await confirm(context, 'تسجيل مخالفة', 'ستُرفع الحالة للعمادة باسم ${s.fullName}.', ok: 'تسجيل', danger: true);
      if (!ok) return;
    }
    _deciding = true;
    try {
      await widget.controller.decide(s.accountId, decision);
    } catch (e) {
      if (mounted) showError(context, e);
    } finally {
      _deciding = false;
    }
  }

  @override
  Widget build(BuildContext context) {
    final c = widget.controller;
    final left = ServerClock.remaining(c.session?.endsAt);
    // اهتزاز عند ظهور حالة حمراء جديدة
    if (c.redCount > _lastRed) HapticFeedback.heavyImpact();
    _lastRed = c.redCount;
    return Column(children: [
      Padding(
        padding: const EdgeInsets.fromLTRB(24, 20, 24, 16),
        child: Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
          Text(ServerClock.format(left),
              textDirection: TextDirection.ltr,
              textAlign: TextAlign.right,
              style: Nz.display(88, color: Nz.accent)),
          const SizedBox(height: 8),
          Text('${c.students.length} طالب${c.redCount > 0 ? ' · ${c.redCount} تنبيه' : ''}',
              style: TextStyle(color: c.redCount > 0 ? Nz.red : Nz.muted, fontWeight: c.redCount > 0 ? FontWeight.w500 : FontWeight.w400)),
        ]),
      ),
      Expanded(
        child: RefreshIndicator(
          onRefresh: c.refresh,
          child: ListView.separated(
            padding: const EdgeInsets.fromLTRB(24, 0, 24, 24),
            itemCount: c.students.length,
            separatorBuilder: (_, __) => const SizedBox.shrink(),
            itemBuilder: (_, i) {
              final s = c.students[i];
              final info = StatusInfo.of(s.status);
              final strong = info.red || s.status == 'power_requested';
              // سطر لكل طالب بخط رفيع تحته؛ المخالفة بتبين بشارة برتقالية معبّاة
              return InkWell(
                onTap: () => _open(s),
                child: Container(
                  padding: const EdgeInsets.symmetric(vertical: 14),
                  decoration: const BoxDecoration(border: Border(bottom: BorderSide(color: Nz.border))),
                  child: Row(children: [
                    SizedBox(
                      width: 52,
                      child: Text(s.seat ?? '—', textDirection: TextDirection.ltr, textAlign: TextAlign.right, style: Nz.display(24, color: strong ? Nz.ink : Nz.muted)),
                    ),
                    const SizedBox(width: 12),
                    Expanded(
                      child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
                        Text(s.fullName, style: TextStyle(fontSize: 15.5, fontWeight: strong ? FontWeight.w500 : FontWeight.w400)),
                        if (s.number != null) Text(s.number!, style: const TextStyle(color: Nz.gray, fontSize: 12.5)),
                      ]),
                    ),
                    const SizedBox(width: 8),
                    Flexible(
                      child: AnimatedSwitcher(
                        duration: const Duration(milliseconds: 260),
                        switchInCurve: Curves.easeOutCubic,
                        child: StatusPill(info.label, key: ValueKey(s.status), color: info.color),
                      ),
                    ),
                  ]),
                ),
              );
            },
          ),
        ),
      ),
    ]);
  }
}
