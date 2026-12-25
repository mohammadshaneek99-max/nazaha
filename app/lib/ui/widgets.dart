import 'dart:async';

import 'package:flutter/material.dart';
import 'package:flutter/services.dart';

import '../core/api.dart';
import '../core/app_flow.dart';
import '../l10n/l10n.dart';
import 'theme.dart';

export 'medical_note.dart';
export 'status_info.dart';

/// Scale-down press feedback used instead of the Material ripple.
class Pressable extends StatefulWidget {
  final Widget child;
  final VoidCallback? onTap;
  const Pressable({super.key, required this.child, this.onTap});
  @override
  State<Pressable> createState() => _PressableState();
}

class _PressableState extends State<Pressable> {
  bool _down = false;
  void _set(bool v) {
    if (widget.onTap != null && _down != v) setState(() => _down = v);
  }

  @override
  Widget build(BuildContext context) {
    return Semantics(
      container: true,
      button: true,
      enabled: widget.onTap != null,
      child: GestureDetector(
        behavior: HitTestBehavior.opaque,
        onTapDown: (_) => _set(true),
        onTapUp: (_) => _set(false),
        onTapCancel: () => _set(false),
        onTap: widget.onTap == null
            ? null
            : () {
                HapticFeedback.selectionClick();
                widget.onTap!();
              },
        child: AnimatedScale(
          scale: _down ? 0.97 : 1,
          duration: const Duration(milliseconds: 120),
          curve: Curves.easeOut,
          child: AnimatedOpacity(
            opacity: widget.onTap == null ? 0.5 : 1,
            duration: const Duration(milliseconds: 150),
            child: widget.child,
          ),
        ),
      ),
    );
  }
}

class PrimaryButton extends StatelessWidget {
  final String label;
  final VoidCallback? onPressed;
  final bool busy;
  final IconData? icon;
  final Color color;
  const PrimaryButton(this.label, {super.key, this.onPressed, this.busy = false, this.icon, this.color = Nz.navy});

  @override
  Widget build(BuildContext context) {
    return _ButtonFrame(
      onTap: busy ? null : onPressed,
      decoration: BoxDecoration(
        color: color,
        borderRadius: BorderRadius.circular(16),
        boxShadow: [BoxShadow(color: color.withValues(alpha: 0.28), blurRadius: 18, offset: const Offset(0, 8))],
      ),
      child: AnimatedSwitcher(
        duration: const Duration(milliseconds: 180),
        child: busy
            ? SizedBox(
                width: 22,
                height: 22,
                child: CircularProgressIndicator(strokeWidth: 2.4, color: Colors.white, semanticsLabel: label),
              )
            : _ButtonLabel(label, icon: icon, color: Colors.white, weight: FontWeight.w700),
      ),
    );
  }
}

class SecondaryButton extends StatelessWidget {
  final String label;
  final VoidCallback? onPressed;
  final Color color;
  final bool busy;
  final IconData? icon;
  const SecondaryButton(this.label, {super.key, this.onPressed, this.color = Nz.ink, this.busy = false, this.icon});

  @override
  Widget build(BuildContext context) {
    return _ButtonFrame(
      onTap: busy ? null : onPressed,
      decoration: BoxDecoration(
        color: Colors.white,
        borderRadius: BorderRadius.circular(16),
        border: Border.all(color: color == Nz.ink ? Nz.border : color),
      ),
      child: busy
          ? SizedBox(width: 20, height: 20, child: CircularProgressIndicator(strokeWidth: 2, semanticsLabel: label))
          : _ButtonLabel(label, icon: icon, color: color, weight: FontWeight.w600),
    );
  }
}

/// The full-width tap area, at least 56 points high, both buttons share.
class _ButtonFrame extends StatelessWidget {
  final VoidCallback? onTap;
  final BoxDecoration decoration;
  final Widget child;
  const _ButtonFrame({required this.onTap, required this.decoration, required this.child});

  @override
  Widget build(BuildContext context) {
    return Pressable(
      onTap: onTap,
      child: Container(
        constraints: const BoxConstraints(minHeight: 56),
        width: double.infinity,
        padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 8),
        decoration: decoration,
        child: Center(heightFactor: 1, child: child),
      ),
    );
  }
}

/// Icon and text of a button; a text too long for one line, or enlarged by the reader, wraps.
class _ButtonLabel extends StatelessWidget {
  final String label;
  final IconData? icon;
  final Color color;
  final FontWeight weight;
  const _ButtonLabel(this.label, {required this.icon, required this.color, required this.weight});

  @override
  Widget build(BuildContext context) {
    return Row(mainAxisSize: MainAxisSize.min, children: [
      if (icon != null) ...[Icon(icon, size: 20, color: color), const SizedBox(width: 8)],
      Flexible(
        child: Text(
          label,
          textAlign: TextAlign.center,
          style: TextStyle(color: color, fontSize: 16, fontWeight: weight),
        ),
      ),
    ]);
  }
}

class NzLogo extends StatelessWidget {
  final double size;
  const NzLogo({super.key, this.size = 32});

  @override
  Widget build(BuildContext context) {
    return ClipRRect(
      borderRadius: BorderRadius.circular(size * 0.23),
      child: Image.asset(
        'assets/brand/logo.png',
        width: size,
        height: size,
        fit: BoxFit.cover,
        filterQuality: FilterQuality.medium,
        // The name is always written next to it.
        excludeFromSemantics: true,
      ),
    );
  }
}

class NzBrand extends StatelessWidget {
  final double size;
  const NzBrand({super.key, this.size = 18});

  @override
  Widget build(BuildContext context) {
    return Row(mainAxisSize: MainAxisSize.min, children: [
      NzLogo(size: size + 12),
      const SizedBox(width: 10),
      Text(tr.appName, style: TextStyle(fontSize: size, fontWeight: FontWeight.w800, color: Nz.navy)),
    ]);
  }
}

class NzCard extends StatelessWidget {
  final Widget child;
  final EdgeInsetsGeometry padding;
  final VoidCallback? onTap;
  final Color? borderColor;
  const NzCard({super.key, required this.child, this.padding = const EdgeInsets.all(18), this.onTap, this.borderColor});

  @override
  Widget build(BuildContext context) {
    final box = Container(
      padding: padding,
      decoration: BoxDecoration(
        color: Nz.card,
        borderRadius: BorderRadius.circular(Nz.radius),
        border: Border.all(color: borderColor ?? Nz.border.withValues(alpha: 0.7), width: borderColor != null ? 1.6 : 1),
        boxShadow: Nz.shadow,
      ),
      child: child,
    );
    return onTap == null ? box : Pressable(onTap: onTap, child: box);
  }
}

class StatusPill extends StatelessWidget {
  final String text;
  final Color color;
  final IconData? icon;
  const StatusPill(this.text, {super.key, required this.color, this.icon});

  @override
  Widget build(BuildContext context) {
    return Container(
      padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 7),
      decoration: BoxDecoration(color: color.withValues(alpha: 0.1), borderRadius: BorderRadius.circular(100)),
      child: Row(mainAxisSize: MainAxisSize.min, children: [
        if (icon != null) ...[Icon(icon, size: 16, color: color), const SizedBox(width: 6)],
        Flexible(child: Text(text, style: TextStyle(color: color, fontSize: 13.5, fontWeight: FontWeight.w600))),
      ]),
    );
  }
}

class FadeSlideIn extends StatelessWidget {
  final Widget child;
  final int delayMs;
  const FadeSlideIn({super.key, required this.child, this.delayMs = 0});

  @override
  Widget build(BuildContext context) {
    return TweenAnimationBuilder<double>(
      tween: Tween(begin: 0, end: 1),
      duration: Duration(milliseconds: 420 + delayMs),
      curve: Interval(delayMs / (420 + delayMs), 1, curve: Curves.easeOutCubic),
      builder: (_, t, c) => Opacity(opacity: t, child: Transform.translate(offset: Offset(0, 14 * (1 - t)), child: c)),
      child: child,
    );
  }
}

void showError(BuildContext context, Object e) {
  showInfo(context, e is ApiError ? e.message : errorText('NZ_UNKNOWN'));
  // No screen can go on without a sign-in, so none is left standing with a button that cannot work.
  if (e is ApiError && e.isAuth) unawaited(leaveExpiredSession());
}

void showInfo(BuildContext context, String msg) {
  ScaffoldMessenger.of(context)
    ..hideCurrentSnackBar()
    ..showSnackBar(SnackBar(content: Text(msg, style: const TextStyle(fontFamily: 'Plex'))));
}

Future<bool> confirm(BuildContext context, String title, String body, {String? ok, bool danger = false}) async {
  final r = await showDialog<bool>(
    context: context,
    builder: (c) => AlertDialog(
      title: Text(title, style: const TextStyle(fontSize: 18, fontWeight: FontWeight.w700)),
      content: Text(body, style: const TextStyle(color: Nz.muted, height: 1.5)),
      actions: [
        TextButton(onPressed: () => Navigator.pop(c, false), child: Text(tr.cancel)),
        FilledButton(
          style: FilledButton.styleFrom(backgroundColor: danger ? Nz.red : Nz.navy),
          onPressed: () => Navigator.pop(c, true),
          child: Text(ok ?? tr.confirm),
        ),
      ],
    ),
  );
  return r == true;
}

/// The chevron that points onward: left in Arabic, right in English.
IconData forwardChevron(BuildContext context) =>
    Directionality.of(context) == TextDirection.rtl ? Icons.chevron_left_rounded : Icons.chevron_right_rounded;

/// Arabic keyboards can type ٠-٩ (or ۰-۹); the server stores numbers and codes with 0-9.
String latinDigits(String s) => s.replaceAllMapped(
      RegExp('[\u0660-\u0669\u06F0-\u06F9]'),
      (m) => (m[0]!.codeUnitAt(0) & 0xF).toString(),
    );
