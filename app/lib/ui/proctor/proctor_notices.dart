import 'package:flutter/material.dart';

import '../../l10n/l10n.dart';
import '../theme.dart';

/// Shown on every proctor screen while the university is in security test mode: a phone that goes
/// silent keeps looking normal, so the list must not be read as covering it. It cannot be dismissed.
class SecurityTestStrip extends StatelessWidget {
  const SecurityTestStrip({super.key});

  static String get text => tr.securityTestOn;

  @override
  Widget build(BuildContext context) => Semantics(
        container: true,
        label: text,
        child: ExcludeSemantics(
          child: Container(
            width: double.infinity,
            color: Nz.amberSoft,
            padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 10),
            child: Row(children: [
              const Icon(Icons.info_outline_rounded, size: 18, color: Nz.amber),
              const SizedBox(width: 8),
              Expanded(
                child: Text(text, style: const TextStyle(color: Nz.amber, fontSize: 13.5, fontWeight: FontWeight.w600, height: 1.35)),
              ),
            ]),
          ),
        ),
      );
}

/// A notice inside a screen: what happened and what to do, in one or two lines.
class NoticeCard extends StatelessWidget {
  final String text;
  final Color color;
  final IconData icon;
  final Widget? action;
  const NoticeCard(this.text, {super.key, this.color = Nz.amber, this.icon = Icons.error_outline_rounded, this.action});

  @override
  Widget build(BuildContext context) => Container(
        width: double.infinity,
        padding: const EdgeInsetsDirectional.fromSTEB(12, 10, 6, 10),
        decoration: BoxDecoration(
          color: color == Nz.red ? Nz.redSoft : Nz.amberSoft,
          borderRadius: BorderRadius.circular(8),
        ),
        child: Row(children: [
          Icon(icon, size: 20, color: color),
          const SizedBox(width: 8),
          Expanded(child: Text(text, style: TextStyle(color: color, fontWeight: FontWeight.w600, fontSize: 13.5, height: 1.4))),
          if (action != null) action!,
        ]),
      );
}

/// Asks why, with quick answers and a free line. Returns null when cancelled, and an empty text
/// when no reason is [required] and none was given.
Future<String?> askReason(
  BuildContext context, {
  required String title,
  required String body,
  required List<String> choices,
  required String ok,
  String? hint,
  bool required = false,
  bool danger = false,
}) {
  String? picked;
  var typed = '';
  return showDialog<String>(
    context: context,
    builder: (c) => StatefulBuilder(
      builder: (c, set) {
        final reason = typed.trim().isNotEmpty ? typed.trim() : picked ?? '';
        return AlertDialog(
          scrollable: true,
          title: Text(title, style: const TextStyle(fontSize: 18, fontWeight: FontWeight.w700)),
          content: Column(mainAxisSize: MainAxisSize.min, crossAxisAlignment: CrossAxisAlignment.start, children: [
            Text(body, style: const TextStyle(color: Nz.muted, height: 1.5)),
            const SizedBox(height: 12),
            Wrap(spacing: 8, runSpacing: 8, children: [
              for (final choice in choices)
                ChoiceChip(
                  label: Text(choice),
                  selected: picked == choice,
                  onSelected: (on) => set(() => picked = on ? choice : null),
                ),
            ]),
            const SizedBox(height: 12),
            TextField(
              onChanged: (v) => set(() => typed = v),
              maxLength: 200,
              decoration: InputDecoration(labelText: hint ?? tr.reasonOther, counterText: ''),
            ),
          ]),
          actions: [
            TextButton(onPressed: () => Navigator.pop(c), child: Text(tr.cancel)),
            FilledButton(
              style: FilledButton.styleFrom(backgroundColor: danger ? Nz.red : Nz.navy),
              onPressed: required && reason.isEmpty ? null : () => Navigator.pop(c, reason),
              child: Text(ok),
            ),
          ],
        );
      },
    ),
  );
}
