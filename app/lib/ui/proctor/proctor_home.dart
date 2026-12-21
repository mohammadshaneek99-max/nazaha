import 'dart:async';

import 'package:flutter/material.dart';
import 'package:intl/intl.dart';

import '../../core/api.dart';
import '../../core/session_store.dart';
import '../../main.dart';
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
  bool _busy = false;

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
    } on ApiError catch (e) {
      if (e.isAuth) {
        await signOutToLogin();
        return;
      }
      if (mounted) showError(context, e);
    } finally {
      if (mounted) setState(() => _loading = false);
    }
  }

  bool get _isDemo => SessionStore.instance.current?.account.institutionCode == 'demo';

  Future<void> _open({String? examId, String? course, String? hall, int? duration, int bots = 0}) async {
    setState(() => _busy = true);
    try {
      final r = await Api.instance.rpc('nz_session_open', {
        'p_token': _token,
        'p_exam_id': examId,
        'p_course': course,
        'p_hall': hall,
        'p_duration_min': duration,
      });
      final id = (r as Map)['id'] as String;
      if (bots > 0) {
        // Demo sessions open pre-filled so a walkthrough starts immediately.
        try {
          await Api.instance.rpc('nz_demo_add_bots', {'p_token': _token, 'p_session_id': id, 'p_count': bots});
        } catch (_) {}
      }
      if (!mounted) return;
      await Navigator.of(context).push(MaterialPageRoute(builder: (_) => SessionScreen(sessionId: id)));
      unawaited(_load());
    } catch (e) {
      if (mounted) showError(context, e);
    } finally {
      if (mounted) setState(() => _busy = false);
    }
  }

  Future<void> _newSession() async {
    final course = TextEditingController();
    final hall = TextEditingController();
    int duration = 60;
    int bots = _isDemo ? 40 : 0;
    final ok = await showModalBottomSheet<bool>(
      context: context,
      isScrollControlled: true,
      builder: (c) => StatefulBuilder(
        builder: (c, set) => Padding(
          padding: EdgeInsets.fromLTRB(24, 24, 24, 24 + MediaQuery.of(c).viewInsets.bottom),
          child: Column(mainAxisSize: MainAxisSize.min, crossAxisAlignment: CrossAxisAlignment.start, children: [
            const Text('جلسة جديدة', style: TextStyle(fontSize: 20, fontWeight: FontWeight.w700)),
            const SizedBox(height: 4),
            const Text('اسم المادة والقاعة اختياريان', style: TextStyle(color: Nz.muted)),
            const SizedBox(height: 16),
            TextField(controller: course, decoration: const InputDecoration(labelText: 'المادة (اختياري)')),
            const SizedBox(height: 12),
            TextField(controller: hall, decoration: const InputDecoration(labelText: 'القاعة (اختياري)')),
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
    if (ok == true) unawaited(_open(course: course.text, hall: hall.text, duration: duration, bots: bots));
  }

  bool _joining = false;

  Future<void> _join() async {
    if (_joining) return;
    final code = TextEditingController();
    final ok = await showDialog<bool>(
      context: context,
      builder: (c) => AlertDialog(
        title: const Text('انضمام لجلسة'),
        content: TextField(
          controller: code,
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
    if (ok != true) return;
    _joining = true;
    try {
      final r = await Api.instance.rpc('nz_session_join', {'p_token': _token, 'p_join_code': code.text.trim()});
      if (!mounted) return;
      await Navigator.of(context).push(MaterialPageRoute(builder: (_) => SessionScreen(sessionId: (r as Map)['id'] as String)));
      unawaited(_load());
    } catch (e) {
      if (mounted) showError(context, e);
    } finally {
      _joining = false;
    }
  }

  @override
  Widget build(BuildContext context) {
    final acc = SessionStore.instance.current!.account;
    final fmt = DateFormat('h:mm a', 'ar');
    final today = DateFormat('EEEE، d/M', 'ar').format(DateTime.now());
    return Scaffold(
      appBar: AppBar(title: const NzBrand(), automaticallyImplyLeading: false, actions: [
        Builder(builder: (c) => IconButton(icon: const Icon(Icons.menu_rounded), onPressed: () => Scaffold.of(c).openEndDrawer())),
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
                Text('أهلاً ${acc.fullName}', style: const TextStyle(fontSize: 24, fontWeight: FontWeight.w800)),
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
                    onTap: _join,
                  ),
                ),
              ]),
            ),
            const SizedBox(height: 26),
            if (_loading)
              const Padding(padding: EdgeInsets.only(top: 40), child: Center(child: CircularProgressIndicator()))
            else ...[
              if (_sessions.isNotEmpty) ...[
                const _Section('جلسات مفتوحة'),
                for (final s in _sessions)
                  _Tile(
                    title: [s['course_name'], s['hall_name']].whereType<String>().join(' · ').ifEmpty('جلسة بدون اسم'),
                    subtitle: s['status'] == 'running' ? 'جارٍ الآن' : 'قيد التحضير',
                    accent: s['status'] == 'running' ? Nz.green : Nz.navy,
                    icon: s['status'] == 'running' ? Icons.timer_outlined : Icons.how_to_reg_outlined,
                    onTap: () async {
                      await Navigator.of(context).push(MaterialPageRoute(builder: (_) => SessionScreen(sessionId: s['id'] as String)));
                      unawaited(_load());
                    },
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
        height: 132,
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
          Text(title, style: TextStyle(color: fg, fontSize: 16, fontWeight: FontWeight.w800)),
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
