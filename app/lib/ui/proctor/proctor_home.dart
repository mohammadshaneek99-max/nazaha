import 'dart:async';

import 'package:flutter/material.dart';
import 'package:intl/intl.dart';

import '../../core/api.dart';
import '../../core/app_flow.dart';
import '../../core/push.dart';
import '../../core/server_clock.dart';
import '../../core/session_store.dart';
import '../../l10n/l10n.dart';
import '../shared/app_menu.dart';
import '../theme.dart';
import '../widgets.dart';
import 'home_model.dart';
import 'proctor_notices.dart';
import 'session_screen.dart';

class ProctorHome extends StatefulWidget {
  /// Shown until the first answer arrives; tests pass a schedule here.
  final ProctorHomeData initial;
  const ProctorHome({super.key, this.initial = const ProctorHomeData()});
  @override
  State<ProctorHome> createState() => _ProctorHomeState();
}

class _ProctorHomeState extends State<ProctorHome> {
  late ProctorHomeData _home = widget.initial;
  bool _loading = true;
  bool _failed = false;
  bool _busy = false;
  String? _showing; // the session on screen

  // Kept: this screen is still on show for a moment after sign-out has cleared the store.
  final _account = SessionStore.instance.current!.account;

  String get _token => SessionStore.instance.current!.token;

  @override
  void initState() {
    super.initState();
    Push.instance.opened.addListener(_openFromPush);
    Push.instance.listen();
    _load();
  }

  @override
  void dispose() {
    Push.instance.opened.removeListener(_openFromPush);
    super.dispose();
  }

  Future<void> _load() async {
    try {
      final r = Map<String, dynamic>.from(await Api.instance.rpc('nz_proctor_home', {'p_token': _token}) as Map);
      ServerClock.sync(r['server_now']);
      _home = ProctorHomeData.fromJson(r);
      _failed = false;
    } catch (e) {
      if (e is ApiError && e.isAuth) {
        await signOutToLogin();
        return;
      }
      _failed = true;
      if (mounted) showError(context, e);
    } finally {
      if (mounted) setState(() => _loading = false);
    }
  }

  bool get _isDemo => _account.institutionCode == 'demo';

  Future<void> _show(String id) async {
    _showing = id;
    await Navigator.of(context).push(MaterialPageRoute(builder: (_) => SessionScreen(sessionId: id)));
    if (_showing == id) _showing = null;
    if (mounted) unawaited(_load());
  }

  /// A tapped alert notification: its session replaces whatever is open on top of this screen.
  void _openFromPush() {
    final id = Push.instance.opened.value;
    if (id == null || !mounted) return;
    Push.instance.opened.value = null;
    if (_showing == id) return;
    final home = ModalRoute.of(context);
    Navigator.of(context).popUntil((route) => route == home);
    unawaited(_show(id));
  }

  /// Shows the session whose id [request] returns. [notFound] replaces the generic text for a missing one.
  Future<void> _enter(Future<String> Function() request, {String? notFound}) async {
    if (_busy) return;
    setState(() => _busy = true);
    try {
      final id = await request();
      if (mounted) await _show(id);
    } catch (e) {
      if (!mounted) return;
      if (notFound != null && e is ApiError && e.code == 'NZ_NOT_FOUND') {
        showInfo(context, notFound);
      } else {
        showError(context, e);
      }
    } finally {
      if (mounted) setState(() => _busy = false);
    }
  }

  Future<void> _open({String? examId, String? course, String? hall, int? duration, int bots = 0}) => _enter(() async {
        final r = await Api.instance.rpc('nz_session_open', {
          'p_token': _token,
          'p_exam_id': examId,
          'p_course': course,
          'p_hall': hall,
          'p_duration_min': duration,
        });
        final id = (r as Map)['id'] as String;
        if (bots > 0) {
          try {
            await Api.instance.rpc('nz_demo_add_bots', {'p_token': _token, 'p_session_id': id, 'p_count': bots});
          } catch (_) {
            // Demo only: the session opens even if the simulated students could not be added.
          }
        }
        return id;
      });

  /// An exam that is not due now, or already has a finished hall, is opened only after a second look.
  Future<void> _openExam(HomeExam e) async {
    if (_busy) return;
    if (e.session == 'ended') {
      final ok = await confirm(
        context,
        tr.examEndedTitle,
        tr.examEndedBody,
        ok: tr.openNewHall,
      );
      if (!ok) return;
    } else if (e.session == null && !e.isNow(ServerClock.now())) {
      final ok = await confirm(context, tr.notDueTitle, tr.notDueBody(e.title, _when(e)), ok: tr.openHall);
      if (!ok) return;
    }
    if (mounted) await _open(examId: e.id);
  }

  /// Hall, day when it is not today, time and length.
  String _when(HomeExam e) {
    final start = e.startsAt;
    final now = DateTime.now();
    final today = start != null && start.year == now.year && start.month == now.month && start.day == now.day;
    return [
      if (start != null && !today) DateFormat('EEEE d/M', tr.localeName).format(start),
      if (start != null) DateFormat('h:mm a', tr.localeName).format(start),
    ].join(' ');
  }

  /// Ended today, from the server; a server that does not list them leaves what this phone saw end.
  List<EndedSession> get _ended =>
      _home.ended ?? [for (final (id, title) in RecentSessions.open) EndedSession(id: id, title: title)];

  Future<void> _newSession() async {
    var course = '';
    var hall = '';
    var duration = 60;
    var bots = _isDemo ? 40 : 0;
    final ok = await showModalBottomSheet<bool>(
      context: context,
      isScrollControlled: true,
      builder: (c) => StatefulBuilder(
        builder: (c, set) => SingleChildScrollView(
          padding: EdgeInsets.fromLTRB(24, 24, 24, 24 + MediaQuery.of(c).viewInsets.bottom),
          child: Column(mainAxisSize: MainAxisSize.min, crossAxisAlignment: CrossAxisAlignment.start, children: [
            Text(tr.newSession, style: const TextStyle(fontSize: 20, fontWeight: FontWeight.w700)),
            const SizedBox(height: 4),
            Text(tr.newSessionOptional, style: const TextStyle(color: Nz.muted)),
            const SizedBox(height: 16),
            TextField(onChanged: (v) => course = v, decoration: InputDecoration(labelText: tr.courseOptional)),
            const SizedBox(height: 12),
            TextField(onChanged: (v) => hall = v, decoration: InputDecoration(labelText: tr.hallOptional)),
            const SizedBox(height: 16),
            Text(tr.examLength, style: const TextStyle(fontWeight: FontWeight.w600)),
            const SizedBox(height: 8),
            Wrap(spacing: 8, children: [
              for (final d in [30, 45, 60, 90, 120, 180])
                ChoiceChip(
                  label: Text(tr.durationMinShort(d)),
                  selected: duration == d,
                  onSelected: (_) => set(() => duration = d),
                  selectedColor: Nz.navy,
                  labelStyle: TextStyle(color: duration == d ? Colors.white : Nz.ink),
                  side: const BorderSide(color: Nz.border),
                  showCheckmark: false,
                ),
            ]),
            if (_isDemo) ...[
              const SizedBox(height: 16),
              Text(tr.botsDemo, style: const TextStyle(fontWeight: FontWeight.w600)),
              const SizedBox(height: 8),
              Wrap(spacing: 8, children: [
                for (final b in [0, 10, 20, 40])
                  ChoiceChip(
                    label: Text(b == 0 ? tr.botsNone : tr.botsCount(b)),
                    selected: bots == b,
                    onSelected: (_) => set(() => bots = b),
                    selectedColor: Nz.navy,
                    labelStyle: TextStyle(color: bots == b ? Colors.white : Nz.ink),
                    side: const BorderSide(color: Nz.border),
                    showCheckmark: false,
                  ),
              ]),
            ],
            const SizedBox(height: 24),
            PrimaryButton(tr.openSession, onPressed: () => Navigator.pop(c, true)),
          ]),
        ),
      ),
    );
    if (ok == true && mounted) await _open(course: course, hall: hall, duration: duration, bots: bots);
  }

  Future<void> _join() async {
    var code = '';
    final ok = await showDialog<bool>(
      context: context,
      builder: (c) => AlertDialog(
        title: Text(tr.joinSession),
        content: TextField(
          onChanged: (v) => code = v,
          autofocus: true,
          keyboardType: TextInputType.number,
          maxLength: 6,
          decoration: InputDecoration(labelText: tr.sessionCode),
        ),
        actions: [
          TextButton(onPressed: () => Navigator.pop(c, false), child: Text(tr.cancel)),
          FilledButton(onPressed: () => Navigator.pop(c, true), child: Text(tr.join)),
        ],
      ),
    );
    if (ok != true || !mounted) return;
    await _enter(notFound: tr.joinNotFound, () async {
      final r = await Api.instance.rpc('nz_session_join', {'p_token': _token, 'p_join_code': latinDigits(code.trim())});
      return (r as Map)['id'] as String;
    });
  }

  @override
  Widget build(BuildContext context) {
    final now = ServerClock.now();
    final today = DateFormat(tr.dateWeekdayPattern, tr.localeName).format(DateTime.now());
    final current = _home.sessions.firstOrNull;
    final next = current == null ? _home.nextExam(now) : null;
    final ended = _ended;
    return Scaffold(
      appBar: AppBar(title: const NzBrand(), automaticallyImplyLeading: false, actions: [
        Builder(
          builder: (c) => IconButton(
            tooltip: tr.menu,
            icon: const Icon(Icons.menu_rounded),
            onPressed: () => Scaffold.of(c).openEndDrawer(),
          ),
        ),
        const SizedBox(width: 4),
      ]),
      endDrawer: const AppMenu(),
      body: SafeArea(
        child: Column(children: [
          if (_home.securityTest) const SecurityTestStrip(),
          Expanded(
            child: RefreshIndicator(
              onRefresh: _load,
              child: ListView(padding: const EdgeInsets.fromLTRB(20, 8, 20, 24), children: [
                FadeSlideIn(
                  child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
                    Text(today, style: const TextStyle(color: Nz.muted, fontSize: 13.5)),
                    const SizedBox(height: 2),
                    Text(tr.helloName(_account.fullName), style: const TextStyle(fontSize: 24, fontWeight: FontWeight.w800)),
                  ]),
                ),
                const SizedBox(height: 18),
                // What he came for goes first: the hall he left open, or the exam that is due.
                if (current != null) ...[
                  _Now(
                    label: current.running ? tr.homeExamRunning : tr.homeHallOpen,
                    title: current.title,
                    action: current.running ? tr.homeBackToExam : tr.homeContinueScanning,
                    onTap: () => _show(current.id),
                  ),
                  const SizedBox(height: 12),
                ] else if (next != null) ...[
                  _Now(
                    label: tr.homeExamNow,
                    title: [next.title, if (next.hallName != null) next.hallName!].join(' · '),
                    detail: _when(next),
                    action: tr.openHall,
                    onTap: _busy ? null : () => _openExam(next),
                  ),
                  const SizedBox(height: 12),
                ],
                FadeSlideIn(
                  delayMs: 60,
                  child: Row(children: [
                    Expanded(
                      child: _Action(
                        icon: Icons.add_rounded,
                        title: tr.newSession,
                        subtitle: tr.newSessionHint,
                        dark: current == null && next == null,
                        onTap: _busy ? null : _newSession,
                      ),
                    ),
                    const SizedBox(width: 12),
                    Expanded(
                      child: _Action(
                        icon: Icons.group_add_outlined,
                        title: tr.joinWithCode,
                        subtitle: tr.joinWithCodeHint,
                        onTap: _busy ? null : _join,
                      ),
                    ),
                  ]),
                ),
                const SizedBox(height: 26),
                if (_loading)
                  const Padding(padding: EdgeInsets.only(top: 40), child: Center(child: CircularProgressIndicator()))
                else if (_failed && _home.sessions.isEmpty && _home.exams.isEmpty)
                  NzCard(
                    child: Column(children: [
                      Text(tr.homeLoadFailed, textAlign: TextAlign.center, style: const TextStyle(color: Nz.muted)),
                      TextButton(
                        onPressed: () {
                          setState(() => _loading = true);
                          _load();
                        },
                        child: Text(tr.retry),
                      ),
                    ]),
                  )
                else ...[
                  if (_home.sessions.length > 1) ...[
                    _Section(tr.homeOtherSessions),
                    for (final s in _home.sessions.skip(1))
                      _Tile(
                        title: s.title,
                        subtitle: s.running ? tr.runningNow : tr.notStarted,
                        accent: s.running ? Nz.green : Nz.navy,
                        icon: s.running ? Icons.timer_outlined : Icons.how_to_reg_outlined,
                        onTap: () => _show(s.id),
                      ),
                    const SizedBox(height: 18),
                  ],
                  if (ended.isNotEmpty) ...[
                    _Section(tr.homeEndedToday),
                    for (final s in ended)
                      _Tile(
                        title: s.title,
                        subtitle: s.canDecide(now)
                            ? tr.homeUndecided(s.openAlerts, DateFormat('h:mm a', tr.localeName).format(ServerClock.toDevice(s.decideUntil!)))
                            : tr.homeSummaryAndCode,
                        accent: s.canDecide(now) ? Nz.red : Nz.muted,
                        icon: s.canDecide(now) ? Icons.error_outline_rounded : Icons.task_alt,
                        onTap: () => _show(s.id),
                      ),
                    const SizedBox(height: 18),
                  ],
                  _Section(tr.homeYourExams),
                  if (_home.exams.isEmpty)
                    NzCard(
                      padding: const EdgeInsets.symmetric(vertical: 28, horizontal: 18),
                      child: Column(children: [
                        const Icon(Icons.event_available_outlined, size: 36, color: Nz.gray),
                        const SizedBox(height: 10),
                        Text(tr.homeNoExamsToday, style: const TextStyle(color: Nz.muted)),
                        const SizedBox(height: 2),
                        Text(tr.homeOpenAnytime, style: const TextStyle(color: Nz.muted, fontSize: 13)),
                      ]),
                    ),
                  for (final e in _home.exams)
                    _Tile(
                      title: e.title,
                      subtitle: [
                        if (e.hallName != null) e.hallName!,
                        if (_when(e).isNotEmpty) _when(e),
                        tr.durationMinutesShort(e.durationMin),
                      ].join(' · '),
                      mark: switch (e.session) {
                        'ended' => tr.ended,
                        'running' => tr.runningNow,
                        'preparing' => tr.hallOpen,
                        _ => null,
                      },
                      icon: Icons.menu_book_outlined,
                      onTap: _busy ? null : () => _openExam(e),
                    ),
                ],
              ]),
            ),
          ),
        ]),
      ),
    );
  }
}

/// The one thing to do now, above everything else on the home screen.
class _Now extends StatelessWidget {
  final String label;
  final String title;
  final String? detail;
  final String action;
  final VoidCallback? onTap;
  const _Now({required this.label, required this.title, required this.action, this.detail, this.onTap});

  @override
  Widget build(BuildContext context) => Pressable(
        onTap: onTap,
        child: Container(
          width: double.infinity,
          padding: const EdgeInsets.all(18),
          decoration: BoxDecoration(color: Nz.navy, borderRadius: BorderRadius.circular(Nz.radius)),
          child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
            Text(label, style: const TextStyle(color: Color(0xFFB9C3DC), fontSize: 13.5, fontWeight: FontWeight.w600)),
            const SizedBox(height: 4),
            Text(title, style: const TextStyle(color: Colors.white, fontSize: 19, fontWeight: FontWeight.w800)),
            if (detail != null && detail!.isNotEmpty)
              Text(detail!, style: const TextStyle(color: Color(0xFFB9C3DC), fontSize: 14)),
            const SizedBox(height: 14),
            Row(children: [
              Text(action, style: const TextStyle(color: Colors.white, fontSize: 16, fontWeight: FontWeight.w700)),
              const SizedBox(width: 6),
              Icon(forwardChevron(context), color: Colors.white, size: 22),
            ]),
          ]),
        ),
      );
}

class _Section extends StatelessWidget {
  final String text;
  const _Section(this.text);
  @override
  Widget build(BuildContext context) => Padding(
        padding: const EdgeInsetsDirectional.only(bottom: 10, start: 4),
        child: Text(text, style: const TextStyle(color: Nz.muted, fontWeight: FontWeight.w700, fontSize: 14)),
      );
}

class _Action extends StatelessWidget {
  final IconData icon;
  final String title;
  final String subtitle;
  final bool dark;
  final VoidCallback? onTap;
  const _Action({required this.icon, required this.title, required this.subtitle, this.dark = false, this.onTap});

  @override
  Widget build(BuildContext context) {
    final fg = dark ? Colors.white : Nz.ink;
    return Pressable(
      onTap: onTap,
      child: Container(
        height: 72 + MediaQuery.textScalerOf(context).scale(60), // 132 at the normal text size
        padding: const EdgeInsets.all(16),
        decoration: BoxDecoration(
          color: dark ? Nz.navy : Colors.white,
          borderRadius: BorderRadius.circular(Nz.radius),
          border: dark ? null : Border.all(color: Nz.border),
          boxShadow: Nz.shadow,
        ),
        child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
          Container(
            width: 40, height: 40,
            decoration: BoxDecoration(
              color: dark ? Colors.white.withValues(alpha: 0.12) : Nz.surface,
              borderRadius: BorderRadius.circular(12),
            ),
            child: Icon(icon, color: dark ? Colors.white : Nz.navy),
          ),
          const Spacer(),
          Text(title, maxLines: 1, overflow: TextOverflow.ellipsis,
              style: TextStyle(color: fg, fontSize: 16, fontWeight: FontWeight.w800)),
          const SizedBox(height: 2),
          Text(subtitle, maxLines: 1, overflow: TextOverflow.ellipsis,
              style: TextStyle(color: dark ? const Color(0xFFB9C3DC) : Nz.muted, fontSize: 12.5)),
        ]),
      ),
    );
  }
}

class _Tile extends StatelessWidget {
  final String title;
  final String subtitle;
  final VoidCallback? onTap;
  final Color accent;
  final IconData icon;

  /// A short state shown at the tile's end, such as "ended".
  final String? mark;
  const _Tile({required this.title, required this.subtitle, this.onTap, this.accent = Nz.navy, this.icon = Icons.event_note_outlined, this.mark});

  @override
  Widget build(BuildContext context) {
    return Padding(
      padding: const EdgeInsets.only(bottom: 10),
      child: NzCard(
        onTap: onTap,
        padding: const EdgeInsets.all(14),
        child: Row(children: [
          Container(
            width: 44, height: 44,
            decoration: BoxDecoration(color: accent.withValues(alpha: 0.1), borderRadius: BorderRadius.circular(12)),
            child: Icon(icon, color: accent, size: 22),
          ),
          const SizedBox(width: 12),
          Expanded(
            child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
              Text(title, style: const TextStyle(fontWeight: FontWeight.w700, fontSize: 15.5)),
              const SizedBox(height: 2),
              Text(subtitle, style: const TextStyle(color: Nz.muted, fontSize: 13)),
            ]),
          ),
          if (mark != null) ...[
            const SizedBox(width: 8),
            Text(mark!, style: const TextStyle(color: Nz.muted, fontSize: 13, fontWeight: FontWeight.w600)),
          ],
          ExcludeSemantics(child: Icon(forwardChevron(context), color: Nz.gray)),
        ]),
      ),
    );
  }
}
