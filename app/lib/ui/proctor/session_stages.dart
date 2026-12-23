import 'package:flutter/material.dart';

import '../../core/proctor_controller.dart';
import '../theme.dart';
import '../widgets.dart';
import 'ready_check.dart';
import 'scan_screen.dart';

/// Before the start: how many are in, and who needs a look.
class PreparingView extends StatelessWidget {
  final ProctorController controller;
  final bool busy;
  final VoidCallback onStart;
  const PreparingView({super.key, required this.controller, required this.busy, required this.onStart});

  @override
  Widget build(BuildContext context) {
    final n = controller.students.length;
    final red = controller.redCount;
    return Padding(
      padding: const EdgeInsets.all(24),
      child: Column(children: [
        const ReadyCheck(),
        const Spacer(),
        Text('$n', style: const TextStyle(fontSize: 72, fontWeight: FontWeight.w700, color: Nz.navy, height: 1)),
        const SizedBox(height: 8),
        const Text('تم المسح', style: TextStyle(color: Nz.muted, fontSize: 16)),
        if (red > 0) ...[
          const SizedBox(height: 12),
          Text('$red بحاجة لمراجعة', style: const TextStyle(color: Nz.red, fontWeight: FontWeight.w600)),
        ],
        if (n > 0) ...[
          const SizedBox(height: 4),
          TextButton(
            onPressed: () => Navigator.of(context).push(MaterialPageRoute(builder: (_) => RosterScreen(controller: controller))),
            child: const Text('قائمة الطلاب', style: TextStyle(color: Nz.navy, fontWeight: FontWeight.w600)),
          ),
        ],
        const Spacer(),
        PrimaryButton('مسح طالب', icon: Icons.qr_code_scanner, onPressed: () {
          Navigator.of(context).push(MaterialPageRoute(builder: (_) => ScanScreen(controller: controller)));
        }),
        const SizedBox(height: 10),
        SecondaryButton('ابدأ الامتحان', busy: busy, onPressed: n == 0 ? null : onStart),
      ]),
    );
  }
}

/// Students checked in before the start. One scanned in the wrong hall is let go here,
/// otherwise his own hall cannot scan him.
class RosterScreen extends StatefulWidget {
  final ProctorController controller;
  const RosterScreen({super.key, required this.controller});
  @override
  State<RosterScreen> createState() => _RosterScreenState();
}

class _RosterScreenState extends State<RosterScreen> {
  final Set<String> _saving = {};

  Future<void> _release(HallStudent s) async {
    final ok = await confirm(context, 'إخراج من القاعة', 'بيطلع ${s.fullName} من هالقاعة، وبتقدر قاعته تمسح جواله.', ok: 'إخراج');
    if (!ok || !mounted) return;
    setState(() => _saving.add(s.accountId));
    try {
      await widget.controller.decide(s.accountId, 'release');
    } catch (e) {
      if (mounted) showError(context, e);
    } finally {
      if (mounted) setState(() => _saving.remove(s.accountId));
    }
  }

  @override
  Widget build(BuildContext context) => Scaffold(
        appBar: AppBar(title: const Text('قائمة الطلاب')),
        body: SafeArea(
          child: ListenableBuilder(
            listenable: widget.controller,
            builder: (_, __) {
              final students = widget.controller.students;
              return ListView.separated(
                padding: const EdgeInsets.symmetric(vertical: 8),
                itemCount: students.length,
                separatorBuilder: (_, __) => const Divider(height: 1),
                itemBuilder: (_, i) {
                  final s = students[i];
                  final info = StatusInfo.of(s.status);
                  return ListTile(
                    title: Text(s.fullName),
                    subtitle: Text([if (s.number != null) s.number!, info.label].join(' · '), style: TextStyle(color: info.color)),
                    trailing: s.status == 'finished'
                        ? null
                        : TextButton(
                            onPressed: _saving.contains(s.accountId) ? null : () => _release(s),
                            child: const Text('إخراج', style: TextStyle(color: Nz.red)),
                          ),
                  );
                },
              );
            },
          ),
        ),
      );
}

/// After the end. The server accepts decisions for another half hour.
class EndedView extends StatefulWidget {
  final ProctorController controller;
  const EndedView({super.key, required this.controller});
  @override
  State<EndedView> createState() => _EndedViewState();
}

class _EndedViewState extends State<EndedView> {
  final Set<String> _saving = {};

  Future<void> _decide(HallStudent s) async {
    final decision = await showModalBottomSheet<String>(
      context: context,
      useSafeArea: true,
      isScrollControlled: true,
      builder: (c) => SafeArea(
        child: SingleChildScrollView(
          padding: const EdgeInsets.fromLTRB(24, 0, 24, 16),
          child: Column(mainAxisSize: MainAxisSize.min, crossAxisAlignment: CrossAxisAlignment.stretch, children: [
            Text(s.fullName, style: const TextStyle(fontSize: 20, fontWeight: FontWeight.w700)),
            const SizedBox(height: 4),
            Text(StatusInfo.of(s.openAlert!).label, style: const TextStyle(color: Nz.red, fontWeight: FontWeight.w600)),
            const SizedBox(height: 20),
            PrimaryButton('قبول العذر', onPressed: () => Navigator.pop(c, 'excuse')),
            const SizedBox(height: 8),
            SecondaryButton('تسجيل مخالفة', color: Nz.red, onPressed: () => Navigator.pop(c, 'violation')),
          ]),
        ),
      ),
    );
    if (decision == null || !mounted) return;
    if (decision == 'violation') {
      final ok = await confirm(context, 'تسجيل مخالفة', 'ستُرفع الحالة للعمادة باسم ${s.fullName}.', ok: 'تسجيل', danger: true);
      if (!ok || !mounted) return;
    }
    setState(() => _saving.add(s.accountId));
    try {
      await widget.controller.decide(s.accountId, decision);
    } catch (e) {
      if (mounted) showError(context, e);
    } finally {
      if (mounted) setState(() => _saving.remove(s.accountId));
    }
  }

  @override
  Widget build(BuildContext context) {
    final students = widget.controller.students;
    final violations = students.where((s) => s.violation).length;
    final open = students.where((s) => s.openAlert != null && !s.violation).toList();
    return Padding(
      padding: const EdgeInsets.all(24),
      child: Column(children: [
        if (open.isEmpty) const Spacer(),
        const Icon(Icons.task_alt, size: 64, color: Nz.green),
        const SizedBox(height: 16),
        const Text('انتهى الامتحان', style: TextStyle(fontSize: 24, fontWeight: FontWeight.w700)),
        const SizedBox(height: 8),
        Text('${students.length} طالب · $violations مخالفة مسجّلة', style: const TextStyle(color: Nz.muted)),
        const SizedBox(height: 4),
        const Text('توقفت المراقبة وانحفظ سجل الامتحان', style: TextStyle(color: Nz.muted)),
        if (open.isEmpty)
          const Spacer()
        else ...[
          const SizedBox(height: 24),
          const Text('تنبيهات بدون قرار. معك نص ساعة من نهاية الامتحان تقرّر فيها.',
              textAlign: TextAlign.center, style: TextStyle(fontWeight: FontWeight.w600)),
          const SizedBox(height: 8),
          Expanded(
            child: ListView.separated(
              itemCount: open.length,
              separatorBuilder: (_, __) => const Divider(height: 1),
              itemBuilder: (_, i) => ListTile(
                contentPadding: EdgeInsets.zero,
                enabled: !_saving.contains(open[i].accountId),
                title: Text(open[i].fullName),
                subtitle: Text(StatusInfo.of(open[i].openAlert!).label, style: const TextStyle(color: Nz.red)),
                trailing: const Icon(Icons.chevron_right),
                onTap: () => _decide(open[i]),
              ),
            ),
          ),
          const SizedBox(height: 8),
        ],
        PrimaryButton('العودة', onPressed: () => Navigator.of(context).pop()),
      ]),
    );
  }
}
