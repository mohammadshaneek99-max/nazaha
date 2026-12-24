import 'package:flutter/material.dart';
import 'package:intl/intl.dart' show DateFormat;

import '../../core/api.dart';
import '../../core/proctor_controller.dart';
import '../../core/server_clock.dart';
import '../theme.dart';
import '../widgets.dart';
import 'hall_scan_widgets.dart' show FillColumn;
import 'live_view.dart';
import 'proctor_notices.dart';
import 'ready_check.dart';
import 'scan_screen.dart';

/// Before the start: how many are in, and who needs a look.
class PreparingView extends StatelessWidget {
  final ProctorController controller;
  final bool busy;
  final VoidCallback onStart;
  const PreparingView({super.key, required this.controller, required this.busy, required this.onStart});

  void _roster(BuildContext context) =>
      Navigator.of(context).push(MaterialPageRoute<void>(builder: (_) => RosterScreen(controller: controller)));

  @override
  Widget build(BuildContext context) {
    final n = controller.students.length;
    final notReady = controller.alertCount;
    return FillColumn(children: [
      if (controller.stale) ...[
        const NoticeCard('لا يوجد اتصال بالسيرفر. بدون اتصال لا يمكن مسح الطلاب ولا بدء الامتحان.', icon: Icons.wifi_off),
        const SizedBox(height: 12),
      ],
      const ReadyCheck(),
      const Spacer(),
      const SizedBox(height: 16),
      Text('$n', style: const TextStyle(fontSize: 72, fontWeight: FontWeight.w700, color: Nz.navy, height: 1)),
      const SizedBox(height: 8),
      const Text('تم المسح', style: TextStyle(color: Nz.muted, fontSize: 16)),
      if (notReady > 0) ...[
        const SizedBox(height: 12),
        TextButton(
          onPressed: () => _roster(context),
          child: Text('$notReady طالب جوالاتهم مش جاهزة. اضغط لتشوفهم', style: const TextStyle(color: Nz.red, fontWeight: FontWeight.w600)),
        ),
      ] else if (n > 0) ...[
        const SizedBox(height: 4),
        TextButton(
          onPressed: () => _roster(context),
          child: const Text('قائمة الطلاب', style: TextStyle(color: Nz.navy, fontWeight: FontWeight.w600)),
        ),
      ],
      const Spacer(),
      const SizedBox(height: 16),
      // Written down now, a colleague can still join if this phone dies.
      Text('زميلك معك؟ رمز الانضمام ${controller.session?.joinCode ?? ''}', style: const TextStyle(color: Nz.muted, fontSize: 14)),
      const SizedBox(height: 12),
      PrimaryButton('مسح طالب', icon: Icons.qr_code_scanner, onPressed: () {
        Navigator.of(context).push(MaterialPageRoute<void>(builder: (_) => ScanScreen(controller: controller)));
      }),
      const SizedBox(height: 10),
      SecondaryButton('ابدأ الامتحان', busy: busy, onPressed: n == 0 ? null : onStart),
    ]);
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
              final notReady = widget.controller.alertCount > 0;
              return ListView.separated(
                padding: const EdgeInsets.symmetric(vertical: 8),
                itemCount: students.length + (notReady ? 1 : 0),
                separatorBuilder: (_, __) => const Divider(height: 1),
                itemBuilder: (_, row) {
                  if (notReady && row == 0) {
                    return const Padding(
                      padding: EdgeInsets.fromLTRB(16, 4, 16, 12),
                      child: NoticeCard('الطالب اللي بالأحمر: خلّه يفتح نزاهة على جواله ويكمل الخطوات.', color: Nz.red),
                    );
                  }
                  final s = students[row - (notReady ? 1 : 0)];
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

/// After the end: what the record says, and the alerts still waiting for a decision.
/// The server accepts the proctor's decisions for half an hour after the end.
class EndedView extends StatefulWidget {
  final ProctorController controller;
  const EndedView({super.key, required this.controller});
  @override
  State<EndedView> createState() => _EndedViewState();
}

class _EndedViewState extends State<EndedView> {
  final Set<String> _saving = {};
  SessionSummary? _summary;

  @override
  void initState() {
    super.initState();
    _loadSummary();
  }

  /// The counts come from the list already on screen; the code and the extras need the server.
  Future<void> _loadSummary() async {
    try {
      final summary = await widget.controller.summary();
      if (mounted) setState(() => _summary = summary);
    } on ApiError {
      // An older server has no summary: the screen stays complete without the record code.
    }
  }

  /// Until when the proctor himself may still decide.
  DateTime? get _decideUntil => widget.controller.session?.endsAt?.add(const Duration(minutes: 30));

  bool get _canDecide {
    final until = _decideUntil;
    return until == null || ServerClock.now().isBefore(until);
  }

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
    String? note;
    if (decision == 'violation') {
      note = await askReason(
        context,
        title: 'تسجيل مخالفة',
        body: 'المخالفة تروح للعمادة باسم ${s.fullName}. شو شفت؟',
        choices: LiveView.violationReasons,
        hint: 'ملاحظة للعمادة (اختياري)',
        ok: 'تسجيل',
        danger: true,
      );
      if (note == null || !mounted) return;
    }
    setState(() => _saving.add(s.accountId));
    try {
      await widget.controller.decide(s.accountId, decision, note: note);
    } catch (e) {
      if (mounted) showError(context, e);
    } finally {
      if (mounted) setState(() => _saving.remove(s.accountId));
    }
  }

  @override
  Widget build(BuildContext context) {
    final c = widget.controller;
    final students = c.students;
    final open = students.where((s) => s.undecided).toList();
    final noPhone = students.where((s) => s.status == 'no_device').length;
    final summary = _summary;
    final code = summary?.verifyCodeGrouped;
    final until = _decideUntil;
    return Column(children: [
      Expanded(
        child: ListView(padding: const EdgeInsets.fromLTRB(24, 24, 24, 8), children: [
          const Icon(Icons.task_alt, size: 56, color: Nz.green),
          const SizedBox(height: 12),
          const Text('انتهى الامتحان', textAlign: TextAlign.center, style: TextStyle(fontSize: 24, fontWeight: FontWeight.w700)),
          const SizedBox(height: 4),
          const Text('كل الجوالات طلعت من وضع الامتحان وانحفظ المحضر', textAlign: TextAlign.center, style: TextStyle(color: Nz.muted)),
          const SizedBox(height: 20),
          NzCard(
            padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 6),
            child: Column(children: [
              _Count('حضروا', students.length),
              _Count('منهم بدون جوال', noPhone),
              if (summary != null) _Count('سلّموا قبل النهاية', summary.leftEarly),
              _Count('مخالفات مسجّلة', c.violationCount, color: c.violationCount > 0 ? Nz.red : null),
              _Count('أعذار مقبولة', students.where((s) => s.excused && !s.violation).length),
              _Count('تنبيهات بدون قرار', open.length, color: open.isNotEmpty ? Nz.red : null),
              if (summary != null && summary.hallReleases > 0) _Count('فكّ طوارئ لكل القاعة', summary.hallReleases),
              if (summary != null && summary.extendedMin > 0) _Count('تمديد (دقيقة)', summary.extendedMin),
            ]),
          ),
          if (code != null) ...[
            const SizedBox(height: 12),
            Semantics(
              container: true,
              label: 'رمز التحقق من المحضر ${summary!.verifyCode!.split('').join(' ')}',
              child: ExcludeSemantics(
                child: Column(children: [
                  const Text('رمز التحقق من المحضر', style: TextStyle(color: Nz.muted, fontSize: 13)),
                  SelectableText(code,
                      textDirection: TextDirection.ltr,
                      style: const TextStyle(fontSize: 20, fontWeight: FontWeight.w700, letterSpacing: 1, fontFeatures: [FontFeature.tabularFigures()])),
                  const Text('المحضر الكامل يُطبع من لوحة الجامعة', style: TextStyle(color: Nz.muted, fontSize: 13)),
                ]),
              ),
            ),
          ],
          if (open.isNotEmpty) ...[
            const SizedBox(height: 20),
            NoticeCard(
              !_canDecide
                  ? 'انتهت مهلة القرار. التنبيهات الباقية تُكتب بالمحضر «بلا قرار»، وتعديلها بعد الآن من إدارة الجامعة.'
                  : until == null
                      ? 'قرّر بالتنبيهات الباقية خلال نصف ساعة من النهاية.'
                      : 'قرّر بالتنبيهات الباقية قبل ${DateFormat('h:mm a', 'ar').format(ServerClock.toDevice(until))}. بعدها تُكتب بالمحضر «بلا قرار».',
              color: Nz.red,
            ),
            const SizedBox(height: 4),
            for (final s in open)
              ListTile(
                contentPadding: EdgeInsets.zero,
                enabled: _canDecide && !_saving.contains(s.accountId),
                title: Text(s.fullName, style: const TextStyle(fontWeight: FontWeight.w600)),
                subtitle: Text(StatusInfo.of(s.openAlert!).label, style: const TextStyle(color: Nz.red)),
                trailing: const Icon(Icons.chevron_right),
                onTap: () => _decide(s),
              ),
          ],
        ]),
      ),
      Padding(
        padding: const EdgeInsets.fromLTRB(24, 8, 24, 16),
        child: PrimaryButton('رجوع للرئيسية', onPressed: () => Navigator.of(context).pop()),
      ),
    ]);
  }
}

class _Count extends StatelessWidget {
  final String label;
  final int value;
  final Color? color;
  const _Count(this.label, this.value, {this.color});

  @override
  Widget build(BuildContext context) => MergeSemantics(
        child: Padding(
          padding: const EdgeInsets.symmetric(vertical: 8),
          child: Row(children: [
            Expanded(child: Text(label, style: TextStyle(color: color ?? Nz.ink, fontSize: 15))),
            Text('$value', style: TextStyle(color: color ?? Nz.ink, fontSize: 17, fontWeight: FontWeight.w700)),
          ]),
        ),
      );
}
