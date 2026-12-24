import 'package:flutter/material.dart';

import '../../core/api.dart';
import '../../core/session_store.dart';
import '../theme.dart';
import '../widgets.dart';
import 'student_words.dart';

/// The signed-in student's exams, newest first, as the server holds them.
Future<List<Map<String, dynamic>>> fetchStudentRecord() async {
  final r = await Api.instance.rpc('nz_student_record', {'p_token': SessionStore.instance.current?.token});
  return (r as List).map((e) => Map<String, dynamic>.from(e as Map)).toList();
}

/// Exam history; violations can be appealed within 14 days (enforced server-side).
class RecordScreen extends StatefulWidget {
  /// Where the record comes from; tests hand in a fixed one.
  final Future<List<Map<String, dynamic>>> Function() load;
  const RecordScreen({super.key, this.load = fetchStudentRecord});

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
      final items = await widget.load();
      if (mounted) setState(() => _items = items);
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
                  Text(_error is ApiError ? (_error as ApiError).message : 'تعذّر فتح السجل', textAlign: TextAlign.center),
                  const SizedBox(height: 16),
                  SecondaryButton('حاول مرة أخرى', onPressed: _load),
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
                          Center(child: Text('لا توجد امتحانات في سجلك حتى الآن', style: TextStyle(color: Nz.muted))),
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
    final recorded = x['recorded'] is Map ? Map<String, dynamic>.from(x['recorded'] as Map) : null;
    final violation = x['violation'] == true;
    final (label, color) = violation
        ? ('مخالفة مسجّلة', StudentInk.red)
        : x['excused'] == true
            ? ('عذر مقبول', StudentInk.amber)
            : x['status'] == 'ended'
                ? ('بدون مخالفة', StudentInk.green)
                : x['status'] == 'preparing'
                    ? ('لم يبدأ بعد', Nz.navy)
                    : ('الامتحان جارٍ', Nz.navy);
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
        // What was recorded comes first: nobody can object to a flag with no reason behind it.
        if (recorded != null) ...[
          const SizedBox(height: 10),
          _RecordedBox(recorded),
        ],
        if (appeal != null) ...[
          const SizedBox(height: 10),
          _appealBox(appeal),
        ] else if (x['can_appeal'] == true) ...[
          const SizedBox(height: 10),
          Align(
            alignment: AlignmentDirectional.centerStart,
            child: OutlinedButton.icon(
              onPressed: () => _appeal(x, recorded),
              icon: const Icon(Icons.gavel_rounded, size: 18),
              label: const Text('اعتراض على المخالفة'),
            ),
          ),
          const Text('يمكنك الاعتراض خلال 14 يوماً من الامتحان، ومرة واحدة فقط.', style: TextStyle(color: Nz.muted, fontSize: 12)),
        ] else if (violation && x['status'] != 'ended') ...[
          const SizedBox(height: 10),
          const Text('يمكنك الاعتراض بعد انتهاء الامتحان.', style: TextStyle(color: Nz.muted, fontSize: 12)),
        ],
      ]),
    );
  }

  Widget _appealBox(Map<String, dynamic> a) {
    final (t, c) = switch (a['status']) {
      'accepted' => ('قُبل اعتراضك وأُلغيت المخالفة', StudentInk.green),
      'rejected' => ('رُفض اعتراضك', StudentInk.red),
      _ => ('اعتراضك عند الجامعة، بانتظار القرار', StudentInk.amber),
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
          Text('رد الجامعة: ${a['decision_note']}', style: const TextStyle(fontSize: 13, color: Nz.muted)),
        ],
      ]),
    );
  }

  Future<void> _appeal(Map<String, dynamic> x, Map<String, dynamic>? recorded) async {
    final c = _drafts.putIfAbsent(x['session_id'], TextEditingController.new);
    final ok = await showDialog<bool>(
      context: context,
      builder: (d) => AlertDialog(
        title: const Text('اعتراض على المخالفة'),
        content: SingleChildScrollView(
          child: Column(mainAxisSize: MainAxisSize.min, crossAxisAlignment: CrossAxisAlignment.start, children: [
            if (recorded != null) ...[
              _RecordedBox(recorded),
              const SizedBox(height: 12),
            ],
            const Text('اكتب ما حدث بالضبط. يصل اعتراضك إلى الجامعة مع سجل الامتحان، ويصلك القرار هنا.',
                style: TextStyle(color: Nz.muted, fontSize: 13)),
            const SizedBox(height: 10),
            TextField(
              controller: c,
              maxLines: 5,
              maxLength: 1000,
              decoration: const InputDecoration(
                labelText: 'اعتراضك',
                alignLabelWithHint: true,
                hintText: 'مثال: أضاءت الشاشة من إشعار ولم ألمس الجوال',
              ),
            ),
          ]),
        ),
        actions: [
          TextButton(onPressed: () => Navigator.pop(d, false), child: const Text('إلغاء')),
          FilledButton(onPressed: () => Navigator.pop(d, true), child: const Text('إرسال الاعتراض')),
        ],
      ),
    );
    if (ok != true) return;
    if (c.text.trim().length < 10) {
      if (mounted) showInfo(context, 'اكتب ما حدث بوضوح أكثر (10 أحرف على الأقل)');
      return;
    }
    try {
      await Api.instance.rpc('nz_student_appeal', {
        'p_token': SessionStore.instance.current?.token,
        'p_session_id': x['session_id'],
        'p_text': c.text.trim(),
      });
      if (mounted) showInfo(context, 'أُرسل اعتراضك إلى الجامعة');
      await _load();
    } catch (e) {
      if (mounted) showError(context, e);
    }
  }
}

/// The alert behind a violation, when the phone reported it, and the proctor's note.
class _RecordedBox extends StatelessWidget {
  final Map<String, dynamic> recorded;
  const _RecordedBox(this.recorded);

  @override
  Widget build(BuildContext context) {
    final at = DateTime.tryParse(recorded['at'] as String? ?? '')?.toLocal();
    final note = recorded['note'] as String?;
    return Container(
      width: double.infinity,
      padding: const EdgeInsets.all(12),
      decoration: BoxDecoration(color: Nz.surface, borderRadius: BorderRadius.circular(10)),
      child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
        const Text('ما سُجّل عليك', style: TextStyle(color: Nz.muted, fontSize: 12)),
        const SizedBox(height: 2),
        Text(recordedReason(recorded['reason'] as String?), style: const TextStyle(fontWeight: FontWeight.w700, fontSize: 14)),
        if (at != null) Text('الساعة ${clockTime(at)}', style: const TextStyle(fontSize: 13)),
        if (note != null) ...[
          const SizedBox(height: 4),
          Text('ملاحظة المراقب: $note', style: const TextStyle(fontSize: 13)),
        ],
      ]),
    );
  }
}
