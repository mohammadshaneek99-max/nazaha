import 'package:flutter/material.dart';

import '../../core/api.dart';
import '../../core/proctor_controller.dart';
import '../theme.dart';
import '../widgets.dart';
import 'proctor_notices.dart';

/// Checks in a student who has no working phone. The name is shown first, to catch a mistyped number.
class NoDeviceScreen extends StatefulWidget {
  final ProctorController controller;
  const NoDeviceScreen({super.key, required this.controller});
  @override
  State<NoDeviceScreen> createState() => _NoDeviceScreenState();
}

class _NoDeviceScreenState extends State<NoDeviceScreen> {
  static const _reasons = ['ما معه جوال', 'جواله معطّل', 'بطاريته ضعيفة', 'ما قدر يدخل على حسابه'];

  final _number = TextEditingController();
  Map<String, dynamic>? _student;
  // Nothing preselected: the record must say what the proctor chose, not a default.
  String? _reason;

  /// Already in this hall with a phone under exam mode.
  bool get _scanned => const {'checked_in', 'power_requested', 'powered_off'}.contains(_student?['state']);
  bool _busy = false;

  @override
  void dispose() {
    _number.dispose();
    super.dispose();
  }

  Future<void> _run(Future<void> Function() action) async {
    if (_busy) return;
    setState(() => _busy = true);
    try {
      await action();
    } catch (e) {
      if (!mounted) return;
      if (e is ApiError && e.code == 'NZ_NOT_FOUND') {
        showInfo(context, 'ما في طالب بهالرقم. تأكد من الرقم الجامعي.');
      } else {
        showError(context, e);
      }
    } finally {
      if (mounted) setState(() => _busy = false);
    }
  }

  Future<void> _find() => _run(() async {
        final number = _number.text.trim();
        if (number.isEmpty) return;
        FocusScope.of(context).unfocus();
        final s = await widget.controller.findStudent(latinDigits(number));
        // Edited while the search was running: this name belongs to the old number.
        if (!mounted || _number.text.trim() != number) return;
        setState(() {
          _student = s;
          _reason = null;
        });
      });

  Future<void> _save() => _run(() async {
        if (_scanned &&
            !await confirm(
              context,
              'جواله ممسوح بهذه القاعة',
              'إذا سجّلته بدون جوال يتوقف وضع الامتحان على جواله. أي تنبيه عليه يبقى بالمحضر لتقرّر فيه.',
              ok: 'حوّله لبدون جوال',
              danger: true,
            )) {
          return;
        }
        await widget.controller.markNoDevice(_student!['university_number'] as String, _reason!);
        if (!mounted) return;
        showInfo(context, 'تم التسجيل');
        Navigator.of(context).pop();
      });

  @override
  Widget build(BuildContext context) {
    final s = _student;
    return Scaffold(
      appBar: AppBar(title: const Text('طالب بدون جوال')),
      body: SafeArea(
        child: ListView(padding: const EdgeInsets.all(24), children: [
          TextField(
            controller: _number,
            keyboardType: TextInputType.number,
            textInputAction: TextInputAction.search,
            onSubmitted: (_) => _find(),
            onChanged: (_) {
              // A different number must never be saved under the previous student's name.
              if (_student != null) setState(() => _student = null);
            },
            decoration: const InputDecoration(labelText: 'الرقم الجامعي', prefixIcon: Icon(Icons.badge_outlined)),
          ),
          const SizedBox(height: 16),
          if (s == null)
            PrimaryButton('ابحث', busy: _busy, onPressed: _find)
          else ...[
            NzCard(
              child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
                Text(s['full_name'] as String, style: const TextStyle(fontSize: 20, fontWeight: FontWeight.w700)),
                const SizedBox(height: 4),
                Text(
                  [s['university_number'], s['faculty']].whereType<String>().join(' · '),
                  style: const TextStyle(color: Nz.muted),
                ),
              ]),
            ),
            const SizedBox(height: 16),
            const Text('السبب', style: TextStyle(fontWeight: FontWeight.w700)),
            const SizedBox(height: 8),
            Wrap(spacing: 8, runSpacing: 8, children: [
              for (final r in _reasons)
                ChoiceChip(label: Text(r), selected: _reason == r, onSelected: (_) => setState(() => _reason = r)),
            ]),
            const SizedBox(height: 16),
            if (_scanned) ...[
              const NoticeCard('هذا الطالب ممسوح بجواله بهذه القاعة.'),
              const SizedBox(height: 12),
            ],
            const Text('إذا معه جوال، يبقى مطفأ على طاولتك.', style: TextStyle(color: Nz.muted, fontSize: 13)),
            const SizedBox(height: 16),
            PrimaryButton('تسجيل', busy: _busy, onPressed: _reason == null ? null : _save),
          ],
        ]),
      ),
    );
  }
}
