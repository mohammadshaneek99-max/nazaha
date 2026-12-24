import 'package:flutter/material.dart';

import '../../l10n/l10n.dart';
import '../theme.dart';
import '../widgets.dart';

/// Shown to a student before the first permission prompt, and from the menu afterwards.
class VisibilityScreen extends StatelessWidget {
  /// On first run the only way on is the button.
  final bool firstRun;
  const VisibilityScreen({super.key, this.firstRun = false});

  static List<String> get _seen => [
    tr.seenExit,
    tr.seenScreen,
    tr.seenBattery,
    tr.seenMoved,
    tr.seenCall,
    tr.seenCamera,
    tr.seenBluetooth,
    tr.seenOffline,
  ];

  static List<String> get _unseen => [
    tr.unseenPhotos,
    tr.unseenScreen,
    tr.unseenRecording,
    tr.unseenCalls,
    tr.unseenLocation,
  ];

  @override
  Widget build(BuildContext context) {
    return PopScope(
      canPop: !firstRun,
      child: Scaffold(
        appBar: AppBar(title: Text(tr.visibilityTitle), automaticallyImplyLeading: !firstRun),
        body: SafeArea(
          child: ListView(padding: const EdgeInsets.fromLTRB(20, 8, 20, 24), children: [
            Text(tr.visibilityWhen, style: const TextStyle(color: Nz.muted)),
            const SizedBox(height: 16),
            _Group(title: tr.visibilitySeen, icon: Icons.visibility_outlined, color: Nz.navy, lines: _seen),
            const SizedBox(height: 14),
            _Group(title: tr.visibilityUnseen, icon: Icons.visibility_off_outlined, color: Nz.green, lines: _unseen),
            const SizedBox(height: 16),
            Text(tr.visibilityAlertNote,
                style: const TextStyle(color: Nz.muted)),
            if (firstRun) ...[
              const SizedBox(height: 16),
              // Asked now, long before any exam, so no system question covers the app at the hall door.
              Text(tr.visibilityPermissions),
              const SizedBox(height: 24),
              PrimaryButton(tr.continueAction, onPressed: () => Navigator.of(context).pop()),
            ],
          ]),
        ),
      ),
    );
  }
}

class _Group extends StatelessWidget {
  final String title;
  final IconData icon;
  final Color color;
  final List<String> lines;
  const _Group({required this.title, required this.icon, required this.color, required this.lines});

  @override
  Widget build(BuildContext context) {
    return NzCard(
      child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
        Row(children: [
          Icon(icon, color: color),
          const SizedBox(width: 10),
          Text(title, style: TextStyle(fontWeight: FontWeight.w700, fontSize: 16, color: color)),
        ]),
        const SizedBox(height: 10),
        for (final line in lines)
          Padding(
            padding: const EdgeInsets.symmetric(vertical: 4),
            child: Row(crossAxisAlignment: CrossAxisAlignment.start, children: [
              Padding(
                padding: const EdgeInsets.only(top: 8),
                child: Icon(Icons.circle, size: 6, color: color),
              ),
              const SizedBox(width: 10),
              Expanded(child: Text(line)),
            ]),
          ),
      ]),
    );
  }
}
