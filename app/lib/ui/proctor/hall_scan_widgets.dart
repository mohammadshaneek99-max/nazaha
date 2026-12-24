import 'package:flutter/material.dart';

import '../../core/ble.dart';
import '../../core/device_kind.dart';
import '../../core/device_radar.dart';
import '../../core/proctor_controller.dart';
import '../theme.dart';
import '../widgets.dart';
import 'presence_label.dart';

/// Column that fills the screen, and scrolls when a small phone or large text leaves too little room.
class FillColumn extends StatelessWidget {
  final List<Widget> children;
  const FillColumn({super.key, required this.children});

  @override
  Widget build(BuildContext context) => CustomScrollView(
        physics: const ClampingScrollPhysics(),
        slivers: [
          SliverFillRemaining(
            hasScrollBody: false,
            child: Padding(padding: const EdgeInsets.all(24), child: Column(children: children)),
          ),
        ],
      );
}

/// Red card shown while the scan is not running, so an empty list is never read as a clean hall.
class ScanHealthNotice extends StatelessWidget {
  final ScanHealth health;
  const ScanHealthNotice(this.health, {super.key});

  static String? message(ScanHealth health) => switch (health) {
        ScanHealth.running || ScanHealth.starting => null,
        ScanHealth.radioOff => 'الاتصال بالأجهزة القريبة مطفي بجوالك. شغّله وبيرجع الفحص لحاله.',
        ScanHealth.noPermission => 'في إذن ناقص. افتح إعدادات الجوال، ادخل على نزاهة، وفعّل كل الأذونات.',
        ScanHealth.locationOff => 'خدمة الموقع مطفية بجوالك. شغّلها وبيرجع الفحص لحاله.',
        ScanHealth.unsupported => 'هالجوال ما بيدعم الفحص. استعمل جوال ثاني.',
        ScanHealth.failed => 'صار خلل بالفحص، وبنحاول نشغّله من جديد.',
      };

  @override
  Widget build(BuildContext context) {
    final text = message(health);
    if (text == null) return const SizedBox.shrink();
    return Padding(
      padding: const EdgeInsets.only(bottom: 10),
      child: NzCard(
        borderColor: Nz.red,
        child: Row(children: [
          const Icon(Icons.error_outline_rounded, color: Nz.red),
          const SizedBox(width: 12),
          Expanded(
            child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
              const Text('الفحص واقف', style: TextStyle(color: Nz.red, fontWeight: FontWeight.w800, fontSize: 16)),
              const SizedBox(height: 4),
              Text(text, style: const TextStyle(fontSize: 13.5, height: 1.45)),
            ]),
          ),
        ]),
      ),
    );
  }
}

/// Registered students recognised by their own beacon, nearest first.
class KnownStudents extends StatelessWidget {
  final ProctorController controller;
  const KnownStudents(this.controller, {super.key});

  @override
  Widget build(BuildContext context) {
    final presence = controller.presence;
    final heard = controller.students.where((s) => presence.strength(s.bleId) != null).toList()
      ..sort((a, b) => presence.strength(b.bleId)!.compareTo(presence.strength(a.bleId)!));
    if (heard.isEmpty) return const SizedBox.shrink();
    return Padding(
      padding: const EdgeInsets.only(bottom: 10),
      child: NzCard(
        padding: EdgeInsets.zero,
        child: Material(
          type: MaterialType.transparency,
          child: ExpansionTile(
            shape: const Border(),
            leading: const Icon(Icons.verified_user_rounded, color: Nz.green),
            title: Text(
              'طلاب نزاهة حواليك: ${heard.length}',
              style: const TextStyle(fontWeight: FontWeight.w700, fontSize: 15),
            ),
            children: [
              for (final s in heard)
                ListTile(
                  dense: true,
                  title: Text(s.fullName, style: const TextStyle(fontWeight: FontWeight.w600)),
                  subtitle: s.seat == null ? null : Text('المقعد ${s.seat}'),
                  trailing: PresenceLabel(presence, s.bleId),
                ),
            ],
          ),
        ),
      ),
    );
  }
}

class ScanTip extends StatelessWidget {
  final String text;
  const ScanTip(this.text, {super.key});
  @override
  Widget build(BuildContext context) => Row(crossAxisAlignment: CrossAxisAlignment.start, children: [
        const Padding(padding: EdgeInsets.only(top: 2), child: Icon(Icons.info_outline_rounded, size: 16, color: Nz.muted)),
        const SizedBox(width: 6),
        Expanded(child: Text(text, style: const TextStyle(color: Nz.muted, fontSize: 12.5, height: 1.45))),
      ]);
}

class DeviceTile extends StatelessWidget {
  final RadarDevice device;
  final VoidCallback onTrack;
  final VoidCallback onIgnore;
  const DeviceTile({super.key, required this.device, required this.onTrack, required this.onIgnore});

  @override
  Widget build(BuildContext context) {
    final d = device;
    final color = d.isTouching ? Nz.red : (d.isClose ? Nz.amber : Nz.muted);
    final icon = switch (DeviceKind.icon(d.kind)) {
      'earbuds' => Icons.headphones_rounded,
      'speaker' => Icons.speaker_rounded,
      'watch' => Icons.watch_rounded,
      'laptop' => Icons.laptop_mac_rounded,
      'tablet' => Icons.tablet_mac_rounded,
      'tv' => Icons.tv_rounded,
      'phone' => Icons.smartphone_rounded,
      _ => Icons.devices_other_rounded,
    };
    return NzCard(
      onTap: onTrack,
      padding: const EdgeInsets.fromLTRB(14, 12, 6, 12),
      child: Row(children: [
        Container(
          width: 42, height: 42, alignment: Alignment.center,
          decoration: BoxDecoration(color: color.withValues(alpha: 0.1), shape: BoxShape.circle),
          child: Icon(icon, color: color, size: 22),
        ),
        const SizedBox(width: 12),
        Expanded(
          child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
            Text(
              d.title,
              maxLines: 1, overflow: TextOverflow.ellipsis,
              style: const TextStyle(fontWeight: FontWeight.w700, fontSize: 15),
            ),
            if (d.subtitle != null) Text(d.subtitle!, style: const TextStyle(color: Nz.muted, fontSize: 12.5)),
            const SizedBox(height: 4),
            SignalBar(level: d.level, color: color),
          ]),
        ),
        const SizedBox(width: 10),
        ConstrainedBox(
          constraints: const BoxConstraints(maxWidth: 112),
          child: Text(d.distance, style: TextStyle(color: color, fontWeight: FontWeight.w700, fontSize: 13)),
        ),
        PopupMenuButton<String>(
          icon: const Icon(Icons.more_vert, size: 20, color: Nz.gray),
          color: Colors.white,
          onSelected: (v) => v == 'track' ? onTrack() : onIgnore(),
          itemBuilder: (_) => const [
            PopupMenuItem(value: 'track', child: Text('تتبّع الجهاز')),
            PopupMenuItem(value: 'ignore', child: Text('تجاهل (جهازي أو جهاز القاعة)')),
          ],
        ),
      ]),
    );
  }
}

class SignalBar extends StatelessWidget {
  final double level;
  final Color color;
  const SignalBar({super.key, required this.level, required this.color});
  @override
  Widget build(BuildContext context) => ClipRRect(
        borderRadius: BorderRadius.circular(4),
        child: LinearProgressIndicator(
          value: level, minHeight: 6, color: color, backgroundColor: Nz.border,
        ),
      );
}

class Radar extends StatefulWidget {
  final Color color;
  const Radar({super.key, required this.color});
  @override
  State<Radar> createState() => _RadarState();
}

class _RadarState extends State<Radar> with SingleTickerProviderStateMixin {
  late final _a = AnimationController(vsync: this, duration: const Duration(milliseconds: 1600))..repeat();
  @override
  void dispose() {
    _a.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) => SizedBox(
        width: 52, height: 52,
        child: AnimatedBuilder(
          animation: _a,
          builder: (_, __) => Stack(alignment: Alignment.center, children: [
            Container(
              width: 24 + 28 * _a.value, height: 24 + 28 * _a.value,
              decoration: BoxDecoration(shape: BoxShape.circle, color: widget.color.withValues(alpha: 0.25 * (1 - _a.value))),
            ),
            Icon(Icons.radar_rounded, color: widget.color, size: 28),
          ]),
        ),
      );
}
