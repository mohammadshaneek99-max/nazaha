import 'package:flutter/material.dart';

import '../core/api.dart';
import 'theme.dart';

/// زر رئيسي بعرض كامل وارتفاع 52.
class PrimaryButton extends StatelessWidget {
  final String label;
  final VoidCallback? onPressed;
  final bool busy;
  final IconData? icon;
  final Color color;
  const PrimaryButton(this.label, {super.key, this.onPressed, this.busy = false, this.icon, this.color = Nz.navy});

  @override
  Widget build(BuildContext context) {
    return SizedBox(
      width: double.infinity,
      height: 52,
      child: FilledButton(
        style: FilledButton.styleFrom(
          backgroundColor: color,
          disabledBackgroundColor: color.withValues(alpha: 0.35),
          shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(8)),
          textStyle: const TextStyle(fontFamily: 'Plex', fontSize: 16, fontWeight: FontWeight.w600),
        ),
        onPressed: busy ? null : onPressed,
        child: busy
            ? const SizedBox(width: 22, height: 22, child: CircularProgressIndicator(strokeWidth: 2.2, color: Colors.white))
            : Row(mainAxisSize: MainAxisSize.min, children: [
                if (icon != null) ...[Icon(icon, size: 20), const SizedBox(width: 8)],
                Text(label),
              ]),
      ),
    );
  }
}

class SecondaryButton extends StatelessWidget {
  final String label;
  final VoidCallback? onPressed;
  final Color color;
  final bool busy;
  const SecondaryButton(this.label, {super.key, this.onPressed, this.color = Nz.ink, this.busy = false});

  @override
  Widget build(BuildContext context) {
    return SizedBox(
      width: double.infinity,
      height: 52,
      child: OutlinedButton(
        style: OutlinedButton.styleFrom(
          foregroundColor: color,
          side: BorderSide(color: color == Nz.ink ? Nz.border : color),
          shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(8)),
          textStyle: const TextStyle(fontFamily: 'Plex', fontSize: 16, fontWeight: FontWeight.w600),
        ),
        onPressed: busy ? null : onPressed,
        child: busy
            ? const SizedBox(width: 20, height: 20, child: CircularProgressIndicator(strokeWidth: 2))
            : Text(label),
      ),
    );
  }
}

/// شعار الدرع واسم التطبيق.
class NzBrand extends StatelessWidget {
  final double size;
  const NzBrand({super.key, this.size = 18});

  @override
  Widget build(BuildContext context) {
    return Row(mainAxisSize: MainAxisSize.min, children: [
      Icon(Icons.shield_outlined, size: size + 4, color: Nz.navy),
      const SizedBox(width: 6),
      Text('نزاهة', style: TextStyle(fontSize: size, fontWeight: FontWeight.w700, color: Nz.navy)),
    ]);
  }
}

/// غلاف الشاشة: مساحة بيضاء وحواف 24.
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
          padding: const EdgeInsets.fromLTRB(24, 16, 24, 16),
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
      title: Text(title, style: const TextStyle(fontSize: 18, fontWeight: FontWeight.w700)),
      content: Text(body, style: const TextStyle(color: Nz.muted, height: 1.5)),
      actions: [
        TextButton(onPressed: () => Navigator.pop(c, false), child: const Text('إلغاء')),
        FilledButton(
          style: FilledButton.styleFrom(backgroundColor: danger ? Nz.red : Nz.navy),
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
        return const StatusInfo('مقفول', Nz.green);
      case 'asleep':
        return const StatusInfo('الشاشة مطفأة', Nz.green);
      case 'ready':
        return const StatusInfo('تم المسح', Nz.green);
      case 'violation':
        return const StatusInfo('مخالفة مسجّلة', Nz.red, red: true);
      case 'exit_attempt':
        return const StatusInfo('حاول الخروج من التطبيق', Nz.red, red: true);
      case 'not_locked':
        return const StatusInfo('الجهاز غير مقفول', Nz.red, red: true);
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
