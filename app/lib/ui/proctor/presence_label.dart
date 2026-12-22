import 'package:flutter/material.dart';

import '../../core/hall_presence.dart';
import '../theme.dart';

/// Distance or last signal of a registered student. Amber only when the phone is heard but far.
class PresenceLabel extends StatelessWidget {
  final HallPresence presence;
  final int bleId;
  const PresenceLabel(this.presence, this.bleId, {super.key});

  @override
  Widget build(BuildContext context) {
    final text = presence.label(bleId);
    if (text == null) return const SizedBox.shrink();
    final color = presence.of(bleId) == Presence.faint ? Nz.amber : Nz.muted;
    return Text(text, style: TextStyle(color: color, fontSize: 12.5));
  }
}
