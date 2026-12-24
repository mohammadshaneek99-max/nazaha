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
import 'proctor_notices.dart';
import 'scan_screen.dart';
import 'sweep_screen.dart';

/// Running exam: countdown and roster, red statuses first.
class LiveView extends StatefulWidget {
  final ProctorController controller;

  /// Opens the extension choices; offered on the list itself in the last five minutes.
  final VoidCallback? onExtend;
  const LiveView({super.key, required this.controller, this.onExtend});

  /// What the proctor saw, offered as one tap when he records a violation.
  static const violationReasons = ['ماسك جواله', 'فتح جواله', 'معه جهاز ثاني', 'ورقة أو كتابة'];

  /// How long an alert has been waiting, in words short enough for the sheet.
  static String since(Duration d) {
    if (d.inSeconds < 60) return 'من أقل من دقيقة';
    if (d.inMinutes < 60) return 'من ${d.inMinutes} دقيقة';
    return 'من أكثر من ساعة';
  }

  /// Whether an answer chosen for a student seen as [seen] no longer fits what he is [now]: a colleague
  /// decided meanwhile, or the alert went away. Letting him go is right whatever changed, and a violation
  /// for something seen by eye does not depend on the phone's status.
  static bool outdated(String decision, String seen, String now) {
    if (decision == 'release' || seen == now) return false;
    return decision != 'violation' || StatusInfo.of(seen).red;
  }

  /// One sentence for the screen reader: who, where, and what is going on.
  static String rowLabel(HallStudent s) => [
        s.fullName,
        if (s.seat != null) 'المقعد ${s.seat}',
        StatusInfo.of(s.status).label,
      ].join('، ');
  @override
  State<LiveView> createState() => _LiveViewState();
}

class _LiveViewState extends State<LiveView> {
  Timer? _t;
  late int _lastRed = widget.controller.redCount;
  final Set<String> _saving = {}; // students whose decision is on its way to the server

  // Alerts re-sort the list every few seconds. It stays put while a finger is on it,
  // or the tap would open the student who just moved there.
  List<HallStudent>? _held;
  String _query = '';

  /// Letters that are typed interchangeably, so «احمد» finds «أحمد».
  static String _plain(String v) => latinDigits(v.toLowerCase())
      .replaceAll(RegExp('[أإآ]'), 'ا')
      .replaceAll('ة', 'ه')
      .replaceAll('ى', 'ي');

  bool _matches(HallStudent s) {
    final q = _plain(_query.trim());
    return q.isEmpty || _plain('${s.fullName} ${s.number ?? ''} ${s.seat ?? ''}').contains(q);
  }

  @override
  void initState() {
    super.initState();
    _t = Timer.periodic(const Duration(seconds: 1), (_) => setState(() {}));
  }

  @override
  void didUpdateWidget(LiveView oldWidget) {
    super.didUpdateWidget(oldWidget);
    final red = widget.controller.redCount;
    if (red > _lastRed) HapticFeedback.heavyImpact();
    _lastRed = red;
  }

  @override
  void dispose() {
    _t?.cancel();
    super.dispose();
  }

  HallStudent _latest(HallStudent s) =>
      widget.controller.students.where((e) => e.accountId == s.accountId).firstOrNull ?? s;

  Future<void> _open(HallStudent s) async {
    if (_saving.contains(s.accountId)) return;
    final info = StatusInfo.of(s.status);
    final isPower = s.status == 'power_requested';
    // `unseen` is amber but still needs a decision: the proctor checks in person.
    final check = ProctorController.isCheck(s.status);
    final actionable = info.red || isPower || s.status == 'unseen' || s.status == 'asleep_check';
    final decision = await showModalBottomSheet<String>(
      context: context,
      isScrollControlled: true,
      useSafeArea: true,
      builder: (c) => SafeArea(
        child: SingleChildScrollView(
          padding: const EdgeInsets.fromLTRB(24, 0, 24, 16),
          child: Column(mainAxisSize: MainAxisSize.min, crossAxisAlignment: CrossAxisAlignment.stretch, children: [
            Text(s.fullName, style: const TextStyle(fontSize: 20, fontWeight: FontWeight.w700)),
            const SizedBox(height: 4),
            Text([if (s.seat != null) 'المقعد ${s.seat}', s.number ?? ''].where((e) => e.isNotEmpty).join(' · '),
                style: const TextStyle(color: Nz.muted)),
            const SizedBox(height: 10),
            // Only this line follows the server; buttons that moved under the finger would be mis-tapped.
            ListenableBuilder(
              listenable: widget.controller,
              builder: (_, __) {
                final latest = _latest(s);
                final now = StatusInfo.of(latest.status);
                final waiting = latest.undecided && latest.alertAt != null
                    ? LiveView.since(ServerClock.now().difference(latest.alertAt!))
                    : null;
                return Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
                  Row(children: [
                    Icon(Icons.circle, size: 10, color: now.color),
                    const SizedBox(width: 8),
                    Expanded(
                      child: Text([now.label, if (waiting != null) waiting].join(' · '),
                          style: TextStyle(color: now.color, fontWeight: FontWeight.w600)),
                    ),
                  ]),
                  if (latest.excused)
                    const Padding(
                      padding: EdgeInsets.only(top: 4),
                      child: Text('انقبل له عذر قبل هيك بهالامتحان', style: TextStyle(color: Nz.muted, fontSize: 13)),
                    ),
                ]);
              },
            ),
            if (s.hasMedical) ...[
              const SizedBox(height: 10),
              MedicalNote.lazy(() async {
                final r = await Api.instance.rpc('nz_medical_note', {
                  'p_token': SessionStore.instance.current?.token,
                  'p_session_id': widget.controller.sessionId,
                  'p_account_id': s.accountId,
                });
                return (r as Map)['note'] as String?;
              }),
            ],
            if (s.newPhone) ...[const SizedBox(height: 10), const NewPhoneNotice()],
            const SizedBox(height: 20),
            if (check) ...[
              PrimaryButton('مرّيت عليه، كله تمام', icon: Icons.check_rounded, onPressed: () => Navigator.pop(c, 'checked')),
              const SizedBox(height: 8),
            ],
            if (isPower) ...[
              PrimaryButton('موافق، يطفي جواله', onPressed: () => Navigator.pop(c, 'approve_power')),
              const SizedBox(height: 8),
              SecondaryButton('رفض', onPressed: () => Navigator.pop(c, 'deny_power')),
              const SizedBox(height: 8),
            ] else if (actionable) ...[
              PrimaryButton('قبول العذر', onPressed: () => Navigator.pop(c, 'excuse')),
              const SizedBox(height: 8),
              SecondaryButton('رجّع جواله لوضع الامتحان', onPressed: () => Navigator.pop(c, 'reactivate')),
              const SizedBox(height: 8),
            ],
            if (s.status == 'violation')
              SecondaryButton('إلغاء المخالفة', onPressed: () => Navigator.pop(c, 'clear_violation'))
            else if (!isPower)
              SecondaryButton('تسجيل مخالفة', color: Nz.red, onPressed: () => Navigator.pop(c, 'violation')),
            if (s.status != 'finished' && s.status != 'no_device') ...[
              const SizedBox(height: 8),
              SecondaryButton('سلّم ورقته وطلع', icon: Icons.logout_rounded, onPressed: () => Navigator.pop(c, 'release')),
            ],
            if (s.status != 'finished') ...[
              const SizedBox(height: 4),
              Row(mainAxisAlignment: MainAxisAlignment.center, children: [
                TextButton(onPressed: () => Navigator.pop(c, 'seat'), child: const Text('رقم المقعد')),
                TextButton(onPressed: () => Navigator.pop(c, 'sweep'), child: const Text('افحصه بجوالك')),
              ]),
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
    String? note;
    if (decision == 'release') {
      final ok = await confirm(context, 'سلّم ورقته', 'يتوقف وضع الامتحان على جوال ${s.fullName} الآن ويطلع من الامتحان.', ok: 'سلّم');
      if (!ok) return;
    } else if (decision == 'violation') {
      note = await askReason(
        context,
        title: 'تسجيل مخالفة',
        body: 'المخالفة تروح للعمادة باسم ${s.fullName}. شو شفت؟',
        choices: LiveView.violationReasons,
        hint: 'ملاحظة للعمادة (اختياري)',
        ok: 'تسجيل',
        danger: true,
      );
      if (note == null) return;
    }
    if (!mounted) return;
    if (LiveView.outdated(decision, s.status, _latest(s).status)) {
      showInfo(context, 'تغيّرت حالة ${s.fullName}. افتح اسمه مرة ثانية وقرّر.');
      return;
    }
    await _send(s, decision, note: note);
  }

  Future<void> _send(HallStudent s, String decision, {String? note}) async {
    setState(() => _saving.add(s.accountId));
    try {
      await widget.controller.decide(s.accountId, decision, note: note);
    } catch (e) {
      if (mounted) showError(context, e);
    } finally {
      if (mounted) setState(() => _saving.remove(s.accountId));
    }
  }

  /// A student who hands in early leaves without an alert: one tap on his row, one to confirm.
  Future<void> _handIn(HallStudent s) async {
    if (_saving.contains(s.accountId)) return;
    final ok = await confirm(context, 'سلّم ورقته', 'يتوقف وضع الامتحان على جوال ${s.fullName} الآن ويطلع من الامتحان.', ok: 'سلّم');
    if (ok && mounted) await _send(s, 'release');
  }

  bool _canHandIn(HallStudent s) =>
      widget.controller.session?.status == 'running' &&
      !StatusInfo.of(s.status).red &&
      !const {'finished', 'no_device', 'power_requested', 'powered_off'}.contains(s.status);

  Future<void> _editSeat(HallStudent s) async {
    var text = s.seat ?? '';
    final seat = await showDialog<String>(
      context: context,
      builder: (c) => AlertDialog(
        title: const Text('رقم المقعد'),
        content: TextFormField(initialValue: text, onChanged: (v) => text = v, autofocus: true, textAlign: TextAlign.center),
        actions: [
          TextButton(onPressed: () => Navigator.pop(c), child: const Text('إلغاء')),
          FilledButton(onPressed: () => Navigator.pop(c, text.trim()), child: const Text('حفظ')),
        ],
      ),
    );
    if (seat == null || seat == (s.seat ?? '')) return;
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
    final students = (_held ?? c.students).where(_matches).toList();
    final alerts = c.alertCount;
    final checks = c.checkCount;
    final lastMinutes = c.session?.endsAt != null && left <= const Duration(minutes: 5);
    return Column(children: [
      Padding(
        padding: const EdgeInsets.fromLTRB(24, 20, 24, 8),
        child: Column(children: [
          FittedBox(
            fit: BoxFit.scaleDown,
            child: Text(ServerClock.format(left),
                semanticsLabel: 'باقي ${left.inMinutes} دقيقة',
                textDirection: TextDirection.ltr,
                style: const TextStyle(fontSize: 48, fontWeight: FontWeight.w700, color: Nz.navy, fontFeatures: [FontFeature.tabularFigures()])),
          ),
          Text(
            [
              '${c.students.length} طالب',
              if (alerts > 0) '$alerts تنبيه',
              if (checks > 0) '$checks للمتابعة',
              if (c.violationCount > 0) '${c.violationCount} مخالفة',
            ].join(' · '),
            style: TextStyle(color: alerts > 0 ? Nz.red : Nz.muted, fontSize: 15, fontWeight: alerts > 0 ? FontWeight.w600 : FontWeight.w400),
          ),
        ]),
      ),
      if (c.stale)
        Padding(
          padding: const EdgeInsets.fromLTRB(16, 4, 16, 4),
          child: NoticeCard(
            c.online
                ? 'السيرفر لا يرد. القائمة قديمة منذ ${DateTime.now().difference(c.updatedAt!).inSeconds} ثانية. راقب القاعة بنفسك.'
                : 'جوالك بدون اتصال. القائمة قديمة منذ ${DateTime.now().difference(c.updatedAt!).inSeconds} ثانية. راقب القاعة بنفسك وتأكد من الإنترنت.',
            icon: Icons.wifi_off,
          ),
        ),
      if (lastMinutes && widget.onExtend != null)
        Padding(
          padding: const EdgeInsets.fromLTRB(16, 4, 16, 4),
          child: NoticeCard(
            'باقي أقل من 5 دقائق. بعد انتهاء الوقت لا يمكن التمديد.',
            icon: Icons.timer_outlined,
            action: TextButton(onPressed: widget.onExtend, child: const Text('مدّد الوقت')),
          ),
        ),
      if (c.students.length > 8)
        Padding(
          padding: const EdgeInsets.fromLTRB(16, 4, 16, 0),
          child: TextField(
            onChanged: (v) => setState(() => _query = v),
            textInputAction: TextInputAction.search,
            decoration: const InputDecoration(
              hintText: 'ابحث بالاسم أو الرقم',
              prefixIcon: Icon(Icons.search),
              isDense: true,
            ),
          ),
        ),
      Expanded(
        child: Listener(
          onPointerDown: (_) => _held = c.students,
          onPointerUp: (_) => _held = null,
          onPointerCancel: (_) => _held = null,
          child: RefreshIndicator(
            onRefresh: c.refresh,
            child: ListView.separated(
              padding: const EdgeInsets.fromLTRB(16, 8, 16, 24),
              itemCount: students.length,
              separatorBuilder: (_, __) => const SizedBox(height: 8),
              itemBuilder: (_, i) {
                final s = students[i];
                final info = StatusInfo.of(s.status);
                final strong = info.red || s.status == 'power_requested';
                final look = ProctorController.isCheck(s.status) || s.status == 'unseen';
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
                        child: Semantics(
                          button: true,
                          label: LiveView.rowLabel(s),
                          child: ExcludeSemantics(
                            child: Row(children: [
                              // The colour alone must not carry the meaning.
                              if (strong || look) ...[
                                Icon(strong ? Icons.error_outline_rounded : Icons.visibility_outlined, size: 20, color: info.color),
                                const SizedBox(width: 10),
                              ],
                              Expanded(
                                child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
                                  Text(s.fullName, style: const TextStyle(fontSize: 16, fontWeight: FontWeight.w600)),
                                  Text(s.seat != null ? 'المقعد ${s.seat}' : (s.number ?? ''), style: const TextStyle(color: Nz.muted, fontSize: 13)),
                                  if (s.status != 'finished' && s.status != 'no_device') PresenceLabel(c.presence, s.bleId),
                                ]),
                              ),
                              const SizedBox(width: 8),
                              ConstrainedBox(
                                constraints: BoxConstraints(maxWidth: MediaQuery.sizeOf(context).width * 0.42),
                                child: Text(
                                  _saving.contains(s.accountId) ? 'جارٍ الحفظ…' : info.label,
                                  textAlign: TextAlign.end,
                                  style: TextStyle(color: info.color, fontSize: 14, fontWeight: strong ? FontWeight.w600 : FontWeight.w400),
                                ),
                              ),
                            ]),
                          ),
                        ),
                      ),
                      if (_canHandIn(s))
                        IconButton(
                          tooltip: 'سلّم ورقته',
                          icon: const Icon(Icons.assignment_turned_in_outlined, color: Nz.navy),
                          onPressed: () => _handIn(s),
                        ),
                    ]),
                  ),
                );
              },
            ),
          ),
        ),
      ),
    ]);
  }
}
