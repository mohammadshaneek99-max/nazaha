import 'dart:async';

import 'package:flutter/material.dart';
import 'package:flutter/services.dart';

import '../../core/api.dart';
import '../../core/proctor_controller.dart';
import '../../core/server_clock.dart';
import '../../core/session_store.dart';
import '../theme.dart';
import '../widgets.dart';
import 'presence_label.dart';
import 'scan_screen.dart';
import 'sweep_screen.dart';

/// Running exam: countdown and roster, red statuses first.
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
    // `unseen` is amber but still needs a decision: the proctor checks in person.
    final check = ProctorController.isCheck(s.status);
    final actionable = info.red || isPower || s.status == 'unseen' || s.status == 'asleep_check';
    final decision = await showModalBottomSheet<String>(
      context: context,
      builder: (c) => SafeArea(
        child: Padding(
          padding: const EdgeInsets.fromLTRB(24, 12, 24, 16),
          child: Column(mainAxisSize: MainAxisSize.min, crossAxisAlignment: CrossAxisAlignment.stretch, children: [
            Center(child: Container(width: 36, height: 4, decoration: BoxDecoration(color: Nz.border, borderRadius: BorderRadius.circular(2)))),
            const SizedBox(height: 16),
            Text(s.fullName, style: const TextStyle(fontSize: 20, fontWeight: FontWeight.w700)),
            const SizedBox(height: 4),
            Text([if (s.seat != null) 'المقعد ${s.seat}', s.number ?? '', if (s.battery != null) 'البطارية ${s.battery}٪'].join(' · '),
                style: const TextStyle(color: Nz.muted)),
            const SizedBox(height: 10),
            Row(children: [
              Icon(Icons.circle, size: 10, color: info.color),
              const SizedBox(width: 8),
              Text(info.label, style: TextStyle(color: info.color, fontWeight: FontWeight.w600)),
            ]),
            if (s.hasMedical) ...[
              const SizedBox(height: 10),
              s.medicalNote != null
                  ? MedicalNote(s.medicalNote!)
                  : MedicalNote.lazy(() async {
                      final r = await Api.instance.rpc('nz_medical_note', {
                        'p_token': SessionStore.instance.current?.token,
                        'p_session_id': widget.controller.session?.id,
                        'p_account_id': s.accountId,
                      });
                      return (r as Map)['note'] as String?;
                    }),
            ],
            if (s.newPhone) ...[const SizedBox(height: 10), const NewPhoneNotice()],
            const SizedBox(height: 20),
            if (s.status != 'finished') ...[
              Row(children: [
                Expanded(child: SecondaryButton('رقم المقعد', onPressed: () => Navigator.pop(c, 'seat'))),
                const SizedBox(width: 8),
                Expanded(child: SecondaryButton('تفتيش', onPressed: () => Navigator.pop(c, 'sweep'))),
              ]),
              const SizedBox(height: 8),
            ],
            if (s.status != 'finished' && s.status != 'no_device') ...[
              SecondaryButton('إخراجه من الامتحان', icon: Icons.logout_rounded, onPressed: () => Navigator.pop(c, 'release')),
              const SizedBox(height: 8),
            ],
            if (check) ...[
              PrimaryButton('شيّكت عليه، تمام', icon: Icons.check_rounded, onPressed: () => Navigator.pop(c, 'checked')),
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
    if (decision == 'seat') return _editSeat(s);
    if (decision == 'sweep') {
      await Navigator.of(context).push(MaterialPageRoute(
        builder: (_) => SweepScreen(controller: widget.controller, accountId: s.accountId, name: s.fullName, seat: s.seat),
      ));
      return;
    }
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

  Future<void> _editSeat(HallStudent s) async {
    final field = TextEditingController(text: s.seat);
    final seat = await showDialog<String>(
      context: context,
      builder: (c) => AlertDialog(
        title: const Text('رقم المقعد'),
        content: TextField(controller: field, autofocus: true, textAlign: TextAlign.center),
        actions: [
          TextButton(onPressed: () => Navigator.pop(c), child: const Text('إلغاء')),
          FilledButton(onPressed: () => Navigator.pop(c, field.text.trim()), child: const Text('حفظ')),
        ],
      ),
    );
    if (seat == null || seat.isEmpty || seat == s.seat) return;
    try {
      await widget.controller.setSeat(s.accountId, seat);
      await widget.controller.refresh();
    } catch (e) {
      if (mounted) showError(context, e);
    }
  }

  @override
  Widget build(BuildContext context) {
    final c = widget.controller;
    final left = ServerClock.remaining(c.session?.endsAt);
    if (c.redCount > _lastRed) HapticFeedback.heavyImpact();
    _lastRed = c.redCount;
    return Column(children: [
      Padding(
        padding: const EdgeInsets.fromLTRB(24, 20, 24, 8),
        child: Column(children: [
          Text(ServerClock.format(left),
              textDirection: TextDirection.ltr,
              style: const TextStyle(fontSize: 48, fontWeight: FontWeight.w700, color: Nz.navy, fontFeatures: [FontFeature.tabularFigures()])),
          Text('${c.students.length} طالب${c.redCount > 0 ? ' · ${c.redCount} تنبيه' : ''}',
              style: TextStyle(color: c.redCount > 0 ? Nz.red : Nz.muted, fontWeight: c.redCount > 0 ? FontWeight.w600 : FontWeight.w400)),
        ]),
      ),
      if (c.stale)
        Container(
          width: double.infinity,
          margin: const EdgeInsets.fromLTRB(16, 4, 16, 4),
          padding: const EdgeInsets.all(12),
          decoration: BoxDecoration(color: Nz.amber.withValues(alpha: 0.1), borderRadius: BorderRadius.circular(8)),
          child: Text(
            'القائمة قديمة: آخر تحديث قبل ${DateTime.now().difference(c.updatedAt!).inSeconds} ثانية. راقب القاعة بنفسك لحد ما يرجع الاتصال.',
            style: const TextStyle(color: Nz.amber, fontWeight: FontWeight.w600, fontSize: 13),
          ),
        ),
      Expanded(
        child: RefreshIndicator(
          onRefresh: c.refresh,
          child: ListView.separated(
            padding: const EdgeInsets.fromLTRB(16, 8, 16, 24),
            itemCount: c.students.length,
            separatorBuilder: (_, __) => const SizedBox(height: 8),
            itemBuilder: (_, i) {
              final s = c.students[i];
              final info = StatusInfo.of(s.status);
              final strong = info.red || s.status == 'power_requested';
              return InkWell(
                borderRadius: BorderRadius.circular(8),
                onTap: () => _open(s),
                child: Container(
                  padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 12),
                  decoration: BoxDecoration(
                    color: strong ? info.color.withValues(alpha: 0.06) : Colors.white,
                    border: Border.all(color: strong ? info.color.withValues(alpha: 0.5) : Nz.border),
                    borderRadius: BorderRadius.circular(8),
                  ),
                  child: Row(children: [
                    Expanded(
                      child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
                        Text(s.fullName, style: const TextStyle(fontWeight: FontWeight.w600)),
                        Text(s.seat != null ? 'المقعد ${s.seat}' : (s.number ?? ''), style: const TextStyle(color: Nz.muted, fontSize: 12.5)),
                        if (s.status != 'finished' && s.status != 'no_device') PresenceLabel(c.presence, s.bleId),
                      ]),
                    ),
                    Text(info.label, style: TextStyle(color: info.color, fontSize: 13, fontWeight: strong ? FontWeight.w600 : FontWeight.w400)),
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
