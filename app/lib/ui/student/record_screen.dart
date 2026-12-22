import 'package:flutter/material.dart';

import '../../core/api.dart';
import '../../core/session_store.dart';
import '../theme.dart';
import '../widgets.dart';

/// Exam history; violations can be appealed within 14 days (enforced server-side).
class RecordScreen extends StatefulWidget {
  const RecordScreen({super.key});

  @override
  State<RecordScreen> createState() => _RecordScreenState();
}

class _RecordScreenState extends State<RecordScreen> {
  List<Map<String, dynamic>>? _items;
  Object? _error;

  /// Kept by session, so a failed send does not lose what the student wrote.
  final _drafts = <Object?, TextEditingController>{};

  @override
  void initState() {
    super.initState();
    _load();
  }

  @override
  void dispose() {
    for (final d in _drafts.values) {
      d.dispose();
    }
    super.dispose();
  }

  Future<void> _load() async {
    setState(() => _error = null);
    try {
      final r = await Api.instance.rpc('nz_student_record', {'p_token': SessionStore.instance.current?.token});
      if (mounted) setState(() => _items = (r as List).map((e) => Map<String, dynamic>.from(e as Map)).toList());
    } catch (e) {
      if (mounted) setState(() => _error = e);
    }
  }

  String _date(Object? iso) {
    final d = iso is String ? DateTime.tryParse(iso)?.toLocal() : null;
    return d == null ? '' : '${d.day}/${d.month}/${d.year}';
  }

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      backgroundColor: Nz.surface,
      appBar: AppBar(title: const Text('سجل امتحاناتي')),
      body: _error != null
          ? Center(
              child: Padding(
                padding: const EdgeInsets.all(24),
                child: Column(mainAxisSize: MainAxisSize.min, children: [
                  Text(_error is ApiError ? (_error as ApiError).message : 'صار خطأ', textAlign: TextAlign.center),
                  const SizedBox(height: 16),
                  SecondaryButton('حاول مرة ثانية', onPressed: _load),
                ]),
              ),
            )
          : _items == null
              ? const Center(child: CircularProgressIndicator())
              : RefreshIndicator(
                  onRefresh: _load,
                  child: _items!.isEmpty
                      ? ListView(children: const [
                          SizedBox(height: 120),
                          Center(child: Text('ما في امتحانات بسجلك لهلأ', style: TextStyle(color: Nz.muted))),
                        ])
                      : ListView.separated(
                          padding: const EdgeInsets.all(16),
                          itemCount: _items!.length,
                          separatorBuilder: (_, __) => const SizedBox(height: 10),
                          itemBuilder: (_, i) => _tile(_items![i]),
                        ),
                ),
    );
  }

  Widget _tile(Map<String, dynamic> x) {
    final appeal = x['appeal'] is Map ? Map<String, dynamic>.from(x['appeal'] as Map) : null;
    final (label, color) = x['violation'] == true
        ? ('مخالفة مسجّلة', Nz.red)
        : x['excused'] == true
            ? ('عذر مقبول', Nz.amber)
            : x['status'] == 'ended'
                ? ('بدون مخالفة', Nz.green)
                : x['status'] == 'preparing'
                    ? ('لسا ما بدأ', Nz.muted)
                    : ('الامتحان جارٍ', Nz.muted);
    return NzCard(
      child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
        Row(children: [
          Expanded(
            child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
              Text((x['course_name'] as String?)?.isNotEmpty == true ? x['course_name'] as String : 'امتحان',
                  style: const TextStyle(fontWeight: FontWeight.w700, fontSize: 15)),
              Text([x['hall_name'] ?? '', _date(x['started_at'])].where((e) => e != '').join(' · '),
                  style: const TextStyle(color: Nz.muted, fontSize: 12.5)),
            ]),
          ),
          StatusPill(label, color: color),
        ]),
        if (appeal != null) ...[
          const SizedBox(height: 10),
          _appealBox(appeal),
        ] else if (x['can_appeal'] == true) ...[
          const SizedBox(height: 10),
          Align(
            alignment: AlignmentDirectional.centerStart,
            child: OutlinedButton.icon(
              onPressed: () => _appeal(x),
              icon: const Icon(Icons.gavel_rounded, size: 18),
              label: const Text('اعتراض على المخالفة'),
            ),
          ),
          const Text('بتقدر تعترض خلال 14 يوم من الامتحان، ومرة وحدة بس.', style: TextStyle(color: Nz.muted, fontSize: 12)),
        ],
      ]),
    );
  }

  Widget _appealBox(Map<String, dynamic> a) {
    final (t, c) = switch (a['status']) {
      'accepted' => ('اعتراضك انقبل وانشالت المخالفة', Nz.green),
      'rejected' => ('اعتراضك انرفض', Nz.red),
      _ => ('اعتراضك عند العمادة، بانتظار القرار', Nz.amber),
    };
    return Container(
      width: double.infinity,
      padding: const EdgeInsets.all(12),
      decoration: BoxDecoration(color: c.withValues(alpha: 0.08), borderRadius: BorderRadius.circular(10)),
      child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
        Text(t, style: TextStyle(color: c, fontWeight: FontWeight.w700)),
        const SizedBox(height: 4),
        Text('«${a['text']}»', style: const TextStyle(fontSize: 13)),
        if ((a['decision_note'] as String?)?.isNotEmpty == true) ...[
          const SizedBox(height: 4),
          Text('رد العمادة: ${a['decision_note']}', style: const TextStyle(fontSize: 13, color: Nz.muted)),
        ],
      ]),
    );
  }

  Future<void> _appeal(Map<String, dynamic> x) async {
    final c = _drafts.putIfAbsent(x['session_id'], TextEditingController.new);
    final ok = await showDialog<bool>(
      context: context,
      builder: (d) => AlertDialog(
        title: const Text('اعتراض على المخالفة'),
        content: SingleChildScrollView(
          child: Column(mainAxisSize: MainAxisSize.min, children: [
            const Text('اكتب شو صار بالضبط. اعتراضك بيوصل للعمادة مع سجل الامتحان، وبيوصلك القرار هون.',
                style: TextStyle(color: Nz.muted, fontSize: 13)),
            const SizedBox(height: 10),
            TextField(
              controller: c,
              maxLines: 5,
              maxLength: 1000,
              decoration: const InputDecoration(hintText: 'مثلاً: الشاشة ضوّت من إشعار وأنا ما لمست الجوال'),
            ),
          ]),
        ),
        actions: [
          TextButton(onPressed: () => Navigator.pop(d, false), child: const Text('إلغاء')),
          FilledButton(onPressed: () => Navigator.pop(d, true), child: const Text('إرسال')),
        ],
      ),
    );
    if (ok != true) return;
    if (c.text.trim().length < 10) {
      if (mounted) showInfo(context, 'اكتب سبب أوضح (10 أحرف على الأقل)');
      return;
    }
    try {
      await Api.instance.rpc('nz_student_appeal', {
        'p_token': SessionStore.instance.current?.token,
        'p_session_id': x['session_id'],
        'p_text': c.text.trim(),
      });
      if (mounted) showInfo(context, 'انبعث اعتراضك للعمادة');
      await _load();
    } catch (e) {
      if (mounted) showError(context, e);
    }
  }
}
