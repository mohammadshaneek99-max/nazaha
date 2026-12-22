import 'package:flutter/material.dart';

import 'theme.dart';

/// The proctor sees that an exemption exists; the details appear on tap. In a running session
/// they are fetched only then, so the server logs who looked.
class MedicalNote extends StatefulWidget {
  final String? note;
  final Future<String?> Function()? load;

  const MedicalNote(this.note, {super.key}) : load = null;
  const MedicalNote.lazy(this.load, {super.key}) : note = null;

  @override
  State<MedicalNote> createState() => _MedicalNoteState();
}

class _MedicalNoteState extends State<MedicalNote> {
  bool _open = false;
  bool _busy = false;
  bool _failed = false;
  String? _loaded;

  @override
  void didUpdateWidget(MedicalNote old) {
    super.didUpdateWidget(old);
    // The scan screen reuses this widget for the next student.
    if (old.note != widget.note) _open = false;
  }

  Future<void> _toggle() async {
    if (_open && !_failed) {
      setState(() => _open = false);
      return;
    }
    final load = widget.load;
    if (load != null && _loaded == null) {
      setState(() => _busy = true);
      try {
        _loaded = await load();
        _failed = false;
      } catch (_) {
        _failed = true;
      }
      if (!mounted) return;
    }
    setState(() {
      _busy = false;
      _open = true;
    });
  }

  String get _label {
    if (!_open) return 'عنده استثناء طبي · اكبس لعرض التفاصيل';
    if (_failed) return 'ما قدرنا نجيب التفاصيل · اكبس وجرّب كمان مرة';
    return 'استثناء طبي: ${widget.note ?? _loaded ?? 'غير متوفر'}';
  }

  @override
  Widget build(BuildContext context) {
    return InkWell(
      borderRadius: BorderRadius.circular(8),
      onTap: _busy ? null : _toggle,
      child: Container(
        constraints: const BoxConstraints(minHeight: 48),
        padding: const EdgeInsets.all(12),
        decoration: BoxDecoration(border: Border.all(color: Nz.amber), borderRadius: BorderRadius.circular(8)),
        child: Row(mainAxisSize: MainAxisSize.min, children: [
          const Icon(Icons.medical_information_outlined, color: Nz.amber, size: 20),
          const SizedBox(width: 8),
          Flexible(child: Text(_label, style: const TextStyle(color: Nz.amber))),
        ]),
      ),
    );
  }
}
