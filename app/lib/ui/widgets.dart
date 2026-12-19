import 'package:flutter/material.dart';
import 'package:flutter/services.dart';

import '../core/api.dart';
import 'theme.dart';

/// يصغر العنصر قليلاً عند اللمس — إحساس ضغط طبيعي بدل التموّج.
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
    return GestureDetector(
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
        scale: _down ? 0.98 : 1,
        duration: const Duration(milliseconds: 120),
        curve: Curves.easeOut,
        child: AnimatedOpacity(
          opacity: widget.onTap == null ? 0.5 : 1,
          duration: const Duration(milliseconds: 150),
          child: widget.child,
        ),
      ),
    );
  }
}

/// الزر المهم بالشاشة: معبّى بلون الشعار. بدون ظل.
class PrimaryButton extends StatelessWidget {
  final String label;
  final VoidCallback? onPressed;
  final bool busy;
  final IconData? icon;
  final Color color;
  const PrimaryButton(this.label, {super.key, this.onPressed, this.busy = false, this.icon, this.color = Nz.accent});

  @override
  Widget build(BuildContext context) {
    final fg = color.computeLuminance() > 0.12 ? Nz.ink : Nz.cream;
    return Pressable(
      onTap: busy ? null : onPressed,
      child: Container(
        height: 56,
        width: double.infinity,
        alignment: Alignment.center,
        decoration: BoxDecoration(color: color, borderRadius: BorderRadius.circular(Nz.radius)),
        child: AnimatedSwitcher(
          duration: const Duration(milliseconds: 180),
          child: busy
              ? SizedBox(width: 22, height: 22, child: CircularProgressIndicator(strokeWidth: 2, color: fg))
              : Row(mainAxisSize: MainAxisSize.min, children: [
                  if (icon != null) ...[Icon(icon, size: 20, color: fg), const SizedBox(width: 8)],
                  Text(label, style: TextStyle(color: fg, fontSize: 16, fontWeight: FontWeight.w500)),
                ]),
        ),
      ),
    );
  }
}

/// زر ثانوي: إطار رفيع بدون تعبئة.
class SecondaryButton extends StatelessWidget {
  final String label;
  final VoidCallback? onPressed;
  final Color color;
  final bool busy;
  final IconData? icon;
  const SecondaryButton(this.label, {super.key, this.onPressed, this.color = Nz.ink, this.busy = false, this.icon});

  @override
  Widget build(BuildContext context) {
    return Pressable(
      onTap: busy ? null : onPressed,
      child: Container(
        height: 56,
        width: double.infinity,
        alignment: Alignment.center,
        decoration: BoxDecoration(
          borderRadius: BorderRadius.circular(Nz.radius),
          border: Border.all(color: color == Nz.ink ? Nz.ink : color),
        ),
        child: busy
            ? const SizedBox(width: 20, height: 20, child: CircularProgressIndicator(strokeWidth: 2))
            : Row(mainAxisSize: MainAxisSize.min, children: [
                if (icon != null) ...[Icon(icon, size: 20, color: color), const SizedBox(width: 8)],
                Text(label, style: TextStyle(color: color, fontSize: 16, fontWeight: FontWeight.w400)),
              ]),
      ),
    );
  }
}

/// شعار التطبيق (صورة). بتتبدّل لما توصل صورة المجسم الجديدة.
class NzLogo extends StatelessWidget {
  final double size;
  final bool glow;
  const NzLogo({super.key, this.size = 32, this.glow = false});

  @override
  Widget build(BuildContext context) {
    return SizedBox(
      width: size,
      height: size,
      child: ClipRRect(
        borderRadius: BorderRadius.circular(size * 0.18),
        child: Image.asset('assets/brand/logo.png', fit: BoxFit.cover, filterQuality: FilterQuality.medium),
      ),
    );
  }
}

/// الشعار مع اسم التطبيق.
class NzBrand extends StatelessWidget {
  final double size;
  const NzBrand({super.key, this.size = 18});

  @override
  Widget build(BuildContext context) {
    return Row(mainAxisSize: MainAxisSize.min, children: [
      NzLogo(size: size + 10),
      const SizedBox(width: 10),
      Text('نزاهة', style: Nz.heading(size + 2, color: Nz.accent)),
    ]);
  }
}

/// قسم بإطار رفيع: بدون تعبئة ولا ظل.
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
        borderRadius: BorderRadius.circular(Nz.radius),
        border: Border.all(color: borderColor ?? Nz.border, width: borderColor != null ? 1.4 : 1),
      ),
      child: child,
    );
    return onTap == null ? box : Pressable(onTap: onTap, child: box);
  }
}

/// شارة حالة. ثلاث أشكال بس:
/// مخالفة = كحلي معبّى، انتبه = إطار كحلي، غير هيك = نقطة ملوّنة ونص.
class StatusPill extends StatelessWidget {
  final String text;
  final Color color;
  final IconData? icon;
  const StatusPill(this.text, {super.key, required this.color, this.icon});

  @override
  Widget build(BuildContext context) {
    final alert = color == Nz.accent;
    final warn = color == Nz.amber;
    final fg = alert ? Nz.cream : (warn ? Nz.accent : Nz.ink);
    return AnimatedContainer(
      duration: const Duration(milliseconds: 260),
      curve: Curves.easeOutCubic,
      padding: EdgeInsets.symmetric(horizontal: alert || warn ? 10 : 0, vertical: alert || warn ? 5 : 0),
      decoration: BoxDecoration(
        color: alert ? Nz.accent : null,
        borderRadius: BorderRadius.circular(Nz.radius),
        border: warn ? Border.all(color: Nz.accent) : null,
      ),
      child: Row(mainAxisSize: MainAxisSize.min, children: [
        if (icon != null) ...[Icon(icon, size: 16, color: fg), const SizedBox(width: 6)]
        else if (!alert && !warn) ...[
          Container(width: 6, height: 6, decoration: BoxDecoration(color: color, shape: BoxShape.circle)),
          const SizedBox(width: 8),
        ],
        Flexible(child: Text(text, style: TextStyle(color: fg, fontSize: 13.5, fontWeight: alert ? FontWeight.w500 : FontWeight.w400))),
      ]),
    );
  }
}

/// ظهور تدريجي بانزلاق خفيف للعناصر عند فتح الشاشة.
class FadeSlideIn extends StatelessWidget {
  final Widget child;
  final int delayMs;
  const FadeSlideIn({super.key, required this.child, this.delayMs = 0});

  @override
  Widget build(BuildContext context) {
    return TweenAnimationBuilder<double>(
      tween: Tween(begin: 0, end: 1),
      duration: Duration(milliseconds: 360 + delayMs),
      curve: Interval(delayMs / (360 + delayMs), 1, curve: Curves.easeOutQuart),
      builder: (_, t, c) => Opacity(opacity: t, child: Transform.translate(offset: Offset(0, 8 * (1 - t)), child: c)),
      child: child,
    );
  }
}

/// غلاف الشاشة.
class NzPage extends StatelessWidget {
  final Widget child;
  final PreferredSizeWidget? appBar;
  final Widget? bottom;
  final Widget? drawer;
  const NzPage({super.key, required this.child, this.appBar, this.bottom, this.drawer});

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      appBar: appBar,
      endDrawer: drawer,
      body: SafeArea(
        child: Padding(
          padding: const EdgeInsets.fromLTRB(24, 16, 24, 20),
          child: Column(children: [
            Expanded(child: child),
            if (bottom != null) bottom!,
          ]),
        ),
      ),
    );
  }
}

void showError(BuildContext context, Object e) {
  final msg = e is ApiError ? e.message : 'حدث خطأ، حاول مرة أخرى';
  ScaffoldMessenger.of(context)
    ..hideCurrentSnackBar()
    ..showSnackBar(SnackBar(content: Text(msg, style: const TextStyle(fontFamily: 'Plex'))));
}

void showInfo(BuildContext context, String msg) {
  ScaffoldMessenger.of(context)
    ..hideCurrentSnackBar()
    ..showSnackBar(SnackBar(content: Text(msg, style: const TextStyle(fontFamily: 'Plex'))));
}

Future<bool> confirm(BuildContext context, String title, String body, {String ok = 'تأكيد', bool danger = false}) async {
  final r = await showDialog<bool>(
    context: context,
    builder: (c) => AlertDialog(
      title: Text(title, style: Nz.heading(20)),
      content: Text(body, style: const TextStyle(color: Nz.muted, height: 1.5)),
      actions: [
        TextButton(onPressed: () => Navigator.pop(c, false), child: const Text('إلغاء')),
        FilledButton(
          style: FilledButton.styleFrom(backgroundColor: Nz.accent, foregroundColor: Nz.cream),
          onPressed: () => Navigator.pop(c, true),
          child: Text(ok),
        ),
      ],
    ),
  );
  return r == true;
}

/// معنى ولون كل حالة طالب كما ترجعها nazaha.student_status.
class StatusInfo {
  final String label;
  final Color color;
  final bool red;
  const StatusInfo(this.label, this.color, {this.red = false});

  static StatusInfo of(String s) {
    switch (s) {
      case 'locked':
        return const StatusInfo('الشاشة شغّالة — خلّيه يطفيها', Nz.amber);
      case 'asleep':
        return const StatusInfo('الشاشة مطفأة', Nz.green);
      case 'asleep_check':
        // آيفون: ما في طريقة نفرّق بين شاشة مطفأة وجوال مطفي، فالمراقب يتأكد بعينه
        return const StatusInfo('الشاشة مطفأة — تحقّق منه', Nz.amber);
      case 'ready':
        return const StatusInfo('تم المسح', Nz.green);
      case 'violation':
        return const StatusInfo('مخالفة مسجّلة', Nz.red, red: true);
      case 'screen_opened':
        return const StatusInfo('فتح جواله', Nz.red, red: true);
      case 'exit_attempt':
        return const StatusInfo('طلع من التطبيق', Nz.red, red: true);
      case 'not_locked':
        return const StatusInfo('خارج نزاهة', Nz.red, red: true);
      case 'offline':
        return const StatusInfo('انقطع الاتصال', Nz.red, red: true);
      case 'unlocked_boot':
        return const StatusInfo('اشتغل الجهاز بدون حجز', Nz.red, red: true);
      case 'device_detected':
        return const StatusInfo('تم رصد جهاز', Nz.red, red: true);
      case 'unexpected_shutdown':
        return const StatusInfo('أُطفئ بدون إذن', Nz.red, red: true);
      case 'power_requested':
        return const StatusInfo('يطلب إطفاء الجهاز', Nz.amber);
      case 'unseen':
        // الجهاز بيحكي إنه مقفول بس جوال المراقب ما شاف إشارته بالبلوتوث: تأكد بعينك
        return const StatusInfo('لم يُرصد بالبلوتوث — تحقّق منه', Nz.amber);
      case 'powered_off':
        return const StatusInfo('مطفأ بإذن', Nz.gray);
      case 'battery_dead':
        return const StatusInfo('نفدت البطارية', Nz.gray);
      case 'no_device':
        return const StatusInfo('بلا جهاز', Nz.gray);
      case 'finished':
        return const StatusInfo('انتهى', Nz.gray);
      default:
        return StatusInfo(s, Nz.gray);
    }
  }
}


/// الاستثناء الطبي معلومة حساسة: المراقب بيشوف إنه في استثناء، والتفاصيل ما بتظهر إلا إذا كبس.
class MedicalNote extends StatefulWidget {
  final String note;
  const MedicalNote(this.note, {super.key});
  @override
  State<MedicalNote> createState() => _MedicalNoteState();
}

class _MedicalNoteState extends State<MedicalNote> {
  bool _open = false;
  @override
  Widget build(BuildContext context) {
    return InkWell(
      borderRadius: BorderRadius.circular(8),
      onTap: () => setState(() => _open = !_open),
      child: Container(
        padding: const EdgeInsets.all(12),
        decoration: BoxDecoration(border: Border.all(color: Nz.amber), borderRadius: BorderRadius.circular(8)),
        child: Row(mainAxisSize: MainAxisSize.min, children: [
          const Icon(Icons.medical_information_outlined, color: Nz.amber, size: 20),
          const SizedBox(width: 8),
          Flexible(
            child: Text(_open ? 'استثناء طبي: ${widget.note}' : 'عنده استثناء طبي · اكبس لعرض التفاصيل',
                style: const TextStyle(color: Nz.amber)),
          ),
        ]),
      ),
    );
  }
}
