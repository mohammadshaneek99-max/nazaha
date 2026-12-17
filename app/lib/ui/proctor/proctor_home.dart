import 'package:flutter/material.dart';
import 'package:intl/intl.dart';

import '../../core/api.dart';
import '../../core/session_store.dart';
import '../../main.dart';
import '../shared/app_menu.dart';
import '../theme.dart';
import '../widgets.dart';
import 'session_screen.dart';

/// رئيسية المراقب: امتحانات اليوم + جلسة جديدة + انضمام برمز.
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

  Future<void> _open({String? examId, String? course, String? hall, int? duration}) async {
    setState(() => _busy = true);
    try {
      final r = await Api.instance.rpc('nz_session_open', {
        'p_token': _token,
        'p_exam_id': examId,
        'p_course': course,
        'p_hall': hall,
        'p_duration_min': duration,
      });
      if (!mounted) return;
      await Navigator.of(context).push(MaterialPageRoute(builder: (_) => SessionScreen(sessionId: (r as Map)['id'] as String)));
      _load();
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
            const SizedBox(height: 24),
            PrimaryButton('فتح الجلسة', onPressed: () => Navigator.pop(c, true)),
          ]),
        ),
      ),
    );
    if (ok == true) _open(course: course.text, hall: hall.text, duration: duration);
  }

  Future<void> _join() async {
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
    try {
      final r = await Api.instance.rpc('nz_session_join', {'p_token': _token, 'p_join_code': code.text.trim()});
      if (!mounted) return;
      await Navigator.of(context).push(MaterialPageRoute(builder: (_) => SessionScreen(sessionId: (r as Map)['id'] as String)));
      _load();
    } catch (e) {
      if (mounted) showError(context, e);
    }
  }

  @override
  Widget build(BuildContext context) {
    final acc = SessionStore.instance.current!.account;
    final fmt = DateFormat('h:mm a', 'ar');
    return Scaffold(
      appBar: AppBar(title: const NzBrand(), automaticallyImplyLeading: false, actions: [
        Builder(builder: (c) => IconButton(icon: const Icon(Icons.menu), onPressed: () => Scaffold.of(c).openEndDrawer())),
      ]),
      endDrawer: const AppMenu(),
      body: SafeArea(
        child: _loading
            ? const Center(child: CircularProgressIndicator())
            : RefreshIndicator(
                onRefresh: _load,
                child: ListView(padding: const EdgeInsets.all(24), children: [
                  Text('أهلاً ${acc.fullName}', style: const TextStyle(fontSize: 20, fontWeight: FontWeight.w700)),
                  const SizedBox(height: 20),
                  if (_sessions.isNotEmpty) ...[
                    const Text('جلسات مفتوحة', style: TextStyle(color: Nz.muted, fontWeight: FontWeight.w600)),
                    const SizedBox(height: 8),
                    for (final s in _sessions)
                      _Tile(
                        title: [s['course_name'], s['hall_name']].whereType<String>().join(' - ').ifEmpty('جلسة بدون اسم'),
                        subtitle: s['status'] == 'running' ? 'جارٍ الآن' : 'قيد التحضير',
                        accent: s['status'] == 'running' ? Nz.green : Nz.navy,
                        onTap: () async {
                          await Navigator.of(context).push(MaterialPageRoute(builder: (_) => SessionScreen(sessionId: s['id'] as String)));
                          _load();
                        },
                      ),
                    const SizedBox(height: 20),
                  ],
                  const Text('امتحانات اليوم', style: TextStyle(color: Nz.muted, fontWeight: FontWeight.w600)),
                  const SizedBox(height: 8),
                  if (_exams.isEmpty)
                    const Padding(
                      padding: EdgeInsets.symmetric(vertical: 24),
                      child: Text('لا توجد امتحانات مجدولة لك اليوم', textAlign: TextAlign.center, style: TextStyle(color: Nz.gray)),
                    ),
                  for (final e in _exams)
                    _Tile(
                      title: (e['course_name'] as String?)?.ifEmpty('بدون اسم') ?? 'بدون اسم',
                      subtitle: [
                        if (e['hall_name'] != null) e['hall_name'],
                        if (e['starts_at'] != null) fmt.format(DateTime.parse(e['starts_at'] as String).toLocal()),
                        '${e['duration_min']} دقيقة',
                      ].join(' · '),
                      onTap: _busy ? null : () => _open(examId: e['id'] as String),
                    ),
                ]),
              ),
      ),
      bottomNavigationBar: SafeArea(
        child: Padding(
          padding: const EdgeInsets.fromLTRB(24, 8, 24, 16),
          child: Column(mainAxisSize: MainAxisSize.min, children: [
            PrimaryButton('جلسة جديدة', busy: _busy, onPressed: _newSession),
            const SizedBox(height: 8),
            SecondaryButton('انضمام برمز', onPressed: _join),
          ]),
        ),
      ),
    );
  }
}

class _Tile extends StatelessWidget {
  final String title;
  final String subtitle;
  final VoidCallback? onTap;
  final Color accent;
  const _Tile({required this.title, required this.subtitle, this.onTap, this.accent = Nz.navy});

  @override
  Widget build(BuildContext context) {
    return Padding(
      padding: const EdgeInsets.only(bottom: 8),
      child: InkWell(
        borderRadius: BorderRadius.circular(8),
        onTap: onTap,
        child: Container(
          padding: const EdgeInsets.all(16),
          decoration: BoxDecoration(border: Border.all(color: Nz.border), borderRadius: BorderRadius.circular(8)),
          child: Row(children: [
            Container(width: 4, height: 36, decoration: BoxDecoration(color: accent, borderRadius: BorderRadius.circular(2))),
            const SizedBox(width: 12),
            Expanded(
              child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
                Text(title, style: const TextStyle(fontWeight: FontWeight.w600, fontSize: 15.5)),
                const SizedBox(height: 2),
                Text(subtitle, style: const TextStyle(color: Nz.muted, fontSize: 13)),
              ]),
            ),
            const Icon(Icons.chevron_left, color: Nz.gray),
          ]),
        ),
      ),
    );
  }
}

extension on String {
  String ifEmpty(String other) => trim().isEmpty ? other : this;
}
