import 'dart:async';

import 'package:flutter/material.dart';
import 'package:intl/intl.dart';

import '../../core/api.dart';
import '../../core/app_flow.dart';
import '../../core/session_store.dart';
import '../shared/app_menu.dart';
import '../theme.dart';
import '../widgets.dart';
import 'session_screen.dart';

class ProctorHome extends StatefulWidget {
  const ProctorHome({super.key});
  @override
  State<ProctorHome> createState() => _ProctorHomeState();
}

class _ProctorHomeState extends State<ProctorHome> {
  List<Map<String, dynamic>> _exams = [];
  List<Map<String, dynamic>> _sessions = [];
  bool _loading = true;
  bool _failed = false;
  bool _busy = false;

  // Kept: this screen is still on show for a moment after sign-out has cleared the store.
  final _account = SessionStore.instance.current!.account;

  String get _token => SessionStore.instance.current!.token;

  @override
  void initState() {
    super.initState();
    _load();
  }

  Future<void> _load() async {
    try {
      final r = Map<String, dynamic>.from(await Api.instance.rpc('nz_proctor_home', {'p_token': _token}) as Map);
      _exams = (r['exams'] as List).map((e) => Map<String, dynamic>.from(e as Map)).toList();
      _sessions = (r['sessions'] as List).map((e) => Map<String, dynamic>.from(e as Map)).toList();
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
    await Navigator.of(context).push(MaterialPageRoute(builder: (_) => SessionScreen(sessionId: id)));
    if (mounted) unawaited(_load());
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
            const Text('جلسة جديدة', style: TextStyle(fontSize: 20, fontWeight: FontWeight.w700)),
            const SizedBox(height: 4),
            const Text('اسم المادة والقاعة اختياريان', style: TextStyle(color: Nz.muted)),
            const SizedBox(height: 16),
            TextField(onChanged: (v) => course = v, decoration: const InputDecoration(labelText: 'المادة (اختياري)')),
            const SizedBox(height: 12),
            TextField(onChanged: (v) => hall = v, decoration: const InputDecoration(labelText: 'القاعة (اختياري)')),
            const SizedBox(height: 16),
            const Text('مدة الامتحان', style: TextStyle(fontWeight: FontWeight.w600)),
            const SizedBox(height: 8),
            Wrap(spacing: 8, children: [
              for (final d in [30, 45, 60, 90, 120, 180])
                ChoiceChip(
                  label: Text('$d د'),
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
              const Text('بوتات (تجريبي): طلاب وهميين بالقاعة', style: TextStyle(fontWeight: FontWeight.w600)),
              const SizedBox(height: 8),
              Wrap(spacing: 8, children: [
                for (final b in [0, 10, 20, 40])
                  ChoiceChip(
                    label: Text(b == 0 ? 'بدون' : '$b بوت'),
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
            PrimaryButton('فتح الجلسة', onPressed: () => Navigator.pop(c, true)),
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
        title: const Text('انضمام لجلسة'),
        content: TextField(
          onChanged: (v) => code = v,
          autofocus: true,
          keyboardType: TextInputType.number,
          maxLength: 6,
          decoration: const InputDecoration(labelText: 'رمز الجلسة (6 أرقام)'),
        ),
        actions: [
          TextButton(onPressed: () => Navigator.pop(c, false), child: const Text('إلغاء')),
          FilledButton(onPressed: () => Navigator.pop(c, true), child: const Text('انضمام')),
        ],
      ),
    );
    if (ok != true || !mounted) return;
    await _enter(notFound: 'ما في جلسة مفتوحة بهالرمز. تأكد من الأرقام.', () async {
      final r = await Api.instance.rpc('nz_session_join', {'p_token': _token, 'p_join_code': latinDigits(code.trim())});
      return (r as Map)['id'] as String;
    });
  }

  @override
  Widget build(BuildContext context) {
    final fmt = DateFormat('h:mm a', 'ar');
    final today = DateFormat('EEEE، d/M', 'ar').format(DateTime.now());
    return Scaffold(
      appBar: AppBar(title: const NzBrand(), automaticallyImplyLeading: false, actions: [
        Builder(
          builder: (c) => IconButton(
            tooltip: 'القائمة',
            icon: const Icon(Icons.menu_rounded),
            onPressed: () => Scaffold.of(c).openEndDrawer(),
          ),
        ),
        const SizedBox(width: 4),
      ]),
      endDrawer: const AppMenu(),
      body: SafeArea(
        child: RefreshIndicator(
          onRefresh: _load,
          child: ListView(padding: const EdgeInsets.fromLTRB(20, 8, 20, 24), children: [
            FadeSlideIn(
              child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
                Text(today, style: const TextStyle(color: Nz.muted, fontSize: 13.5)),
                const SizedBox(height: 2),
                Text('أهلاً ${_account.fullName}', style: const TextStyle(fontSize: 24, fontWeight: FontWeight.w800)),
              ]),
            ),
            const SizedBox(height: 18),
            FadeSlideIn(
              delayMs: 60,
              child: Row(children: [
                Expanded(
                  child: _Action(
                    icon: Icons.add_rounded,
                    title: 'جلسة جديدة',
                    subtitle: 'افتح قاعة وامسح الطلاب',
                    dark: true,
                    onTap: _busy ? null : _newSession,
                  ),
                ),
                const SizedBox(width: 12),
                Expanded(
                  child: _Action(
                    icon: Icons.group_add_outlined,
                    title: 'انضمام برمز',
                    subtitle: 'شارك زميلك المراقبة',
                    onTap: _busy ? null : _join,
                  ),
                ),
              ]),
            ),
            const SizedBox(height: 26),
            if (_loading)
              const Padding(padding: EdgeInsets.only(top: 40), child: Center(child: CircularProgressIndicator()))
            else if (_failed && _sessions.isEmpty && _exams.isEmpty)
              NzCard(
                child: Column(children: [
                  const Text('ما قدرنا نجيب جلساتك وامتحاناتك', textAlign: TextAlign.center, style: TextStyle(color: Nz.muted)),
                  TextButton(
                    onPressed: () {
                      setState(() => _loading = true);
                      _load();
                    },
                    child: const Text('جرّب مرة ثانية'),
                  ),
                ]),
              )
            else ...[
              if (_sessions.isNotEmpty) ...[
                const _Section('جلسات مفتوحة'),
                for (final s in _sessions)
                  _Tile(
                    title: [s['course_name'], s['hall_name']].whereType<String>().join(' · ').ifEmpty('جلسة بدون اسم'),
                    subtitle: s['status'] == 'running' ? 'جارٍ الآن' : 'قيد التحضير',
                    accent: s['status'] == 'running' ? Nz.green : Nz.navy,
                    icon: s['status'] == 'running' ? Icons.timer_outlined : Icons.how_to_reg_outlined,
                    onTap: () => _show(s['id'] as String),
                  ),
                const SizedBox(height: 18),
              ],
              if (RecentSessions.open.isNotEmpty) ...[
                const _Section('انتهت قبل شوي'),
                for (final (id, title) in RecentSessions.open)
                  _Tile(
                    title: title,
                    subtitle: 'القرارات مفتوحة نص ساعة من النهاية',
                    accent: Nz.muted,
                    icon: Icons.task_alt,
                    onTap: () => _show(id),
                  ),
                const SizedBox(height: 18),
              ],
              const _Section('امتحانات اليوم'),
              if (_exams.isEmpty)
                const NzCard(
                  padding: EdgeInsets.symmetric(vertical: 28, horizontal: 18),
                  child: Column(children: [
                    Icon(Icons.event_available_outlined, size: 36, color: Nz.gray),
                    SizedBox(height: 10),
                    Text('ما في امتحانات مجدولة إلك اليوم', style: TextStyle(color: Nz.muted)),
                    SizedBox(height: 2),
                    Text('بتقدر تفتح جلسة جديدة بأي وقت', style: TextStyle(color: Nz.gray, fontSize: 13)),
                  ]),
                ),
              for (final e in _exams)
                _Tile(
                  title: (e['course_name'] as String?)?.ifEmpty('بدون اسم') ?? 'بدون اسم',
                  subtitle: [
                    if (e['hall_name'] != null) e['hall_name'],
                    if (e['starts_at'] != null) fmt.format(DateTime.parse(e['starts_at'] as String).toLocal()),
                    '${e['duration_min']} دقيقة',
                  ].join(' · '),
                  icon: Icons.menu_book_outlined,
                  onTap: _busy ? null : () => _open(examId: e['id'] as String),
                ),
            ],
          ]),
        ),
      ),
    );
  }
}

class _Section extends StatelessWidget {
  final String text;
  const _Section(this.text);
  @override
  Widget build(BuildContext context) => Padding(
        padding: const EdgeInsets.only(bottom: 10, right: 4),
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
          gradient: dark ? const LinearGradient(colors: [Nz.navy, Nz.navySoft], begin: Alignment.topRight, end: Alignment.bottomLeft) : null,
          color: dark ? null : Colors.white,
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
  const _Tile({required this.title, required this.subtitle, this.onTap, this.accent = Nz.navy, this.icon = Icons.event_note_outlined});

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
          const Icon(Icons.chevron_left_rounded, color: Nz.gray),
        ]),
      ),
    );
  }
}

extension on String {
  String ifEmpty(String other) => trim().isEmpty ? other : this;
}
