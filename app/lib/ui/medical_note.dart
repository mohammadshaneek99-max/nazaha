import 'package:flutter/material.dart';

import 'theme.dart';

/// Medical exemptions are sensitive: the proctor sees that one exists, and the
/// details appear only on tap. In a running session the text is fetched on
/// demand so that every view is logged server-side.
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
  String? _text;

  Future<void> _toggle() async {
    if (_open) {
      setState(() => _open = false);
      if (_failed) _text = null;
      return;
    }
    _text ??= widget.note;
    final load = widget.load;
    if (_text == null && load != null) {
      setState(() {
        _busy = true;
        _failed = false;
      });
      try {
        _text = await load();
      } catch (_) {
        _failed = true;
      }
      if (!mounted) return;
      setState(() => _busy = false);
    }
    setState(() => _open = true);
  }

  String get _label {
    if (!_open) return 'عنده استثناء طبي · اكبس لعرض التفاصيل';
    if (_failed) return 'ما قدرنا نجيب التفاصيل · اكبس وجرّب كمان مرة';
    return 'استثناء طبي: ${_text ?? 'غير متوفر'}';
  }

  @override
  Widget build(BuildContext context) {
    return InkWell(
      borderRadius: BorderRadius.circular(8),
      onTap: _busy ? null : _toggle,
      child: Container(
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
