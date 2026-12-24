import 'package:flutter/material.dart';

import '../../l10n/l10n.dart';
import '../widgets.dart';

/// Logo and name on blue. Beside each other when the keyboard leaves little room.
class LoginHeader extends StatelessWidget {
  static const minHeight = 84.0;

  const LoginHeader({super.key});

  static const _name = TextStyle(fontWeight: FontWeight.w800, color: Colors.white, height: 1.25);

  @override
  Widget build(BuildContext context) => ClipRect(
        child: Stack(fit: StackFit.expand, children: [
          // The shield from the logo, large and faint.
          const Positioned(
            top: -70,
            left: -110,
            child: Icon(Icons.shield_outlined, size: 460, color: Color(0xFF16254B)),
          ),
          SafeArea(
            bottom: false,
            child: LayoutBuilder(
              builder: (context, box) => FittedBox(
                // While the keyboard slides in, the outgoing layout shrinks with the space it has.
                fit: BoxFit.scaleDown,
                child: AnimatedSwitcher(
                  duration: const Duration(milliseconds: 220),
                  child: box.maxHeight < 230
                      ? Row(
                          key: const ValueKey('compact'),
                          mainAxisSize: MainAxisSize.min,
                          children: [
                            const NzLogo(size: 48),
                            const SizedBox(width: 14),
                            Text(tr.appName, style: _name.copyWith(fontSize: 24)),
                          ],
                        )
                      : Column(
                          key: const ValueKey('full'),
                          mainAxisSize: MainAxisSize.min,
                          children: [
                            const NzLogo(size: 112),
                            const SizedBox(height: 18),
                            Text(tr.appName, style: _name.copyWith(fontSize: 34)),
                            const SizedBox(height: 2),
                            Text(tr.appTagline, style: const TextStyle(color: Color(0xFFB9C3DC), fontSize: 16)),
                          ],
                        ),
                ),
              ),
            ),
          ),
        ]),
      );
}
