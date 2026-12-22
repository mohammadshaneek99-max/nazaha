import 'dart:async';
import 'dart:io';

import 'package:flutter/foundation.dart';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';

import '../../core/ble.dart';
import '../../core/device_kind.dart';
import '../../core/device_radar.dart';
import '../../core/distance_calibration.dart';
import '../../core/proctor_controller.dart';
import '../../core/signal.dart';
import '../theme.dart';
import '../widgets.dart';
import 'presence_label.dart';

/// Hall device detector. No text or icon here may name the detection method:
/// a student who glances at the screen must not learn how to evade it.
class HallScanScreen extends StatefulWidget {
  final ProctorController controller;
  final DeviceRadar? radar; // injected in tests
  final bool startScan;
  const HallScanScreen({super.key, required this.controller, this.radar, this.startScan = true});
  @override
  State<HallScanScreen> createState() => _HallScanScreenState();
}

class _HallScanScreenState extends State<HallScanScreen> {
  late final DeviceRadar _radar = widget.radar ?? DeviceRadar();
  late final ValueListenable<ScanHealth> _health =
      widget.startScan ? BleService.instance.scanHealth : ValueNotifier(ScanHealth.running);
  Timer? _tick;
  DateTime _lastPaint = DateTime(0);

  // The list re-sorts by signal; it stays put while a finger is on it so the tap hits the device it aimed at.
  List<RadarDevice>? _held;

  @override
  void initState() {
    super.initState();
    _radar.bindSession(widget.controller.sessionId);
    _radar.addListener(_onRadar);
    if (widget.startScan) {
      BleService.instance.startScan(
        onDevice: (d) => _radar.feed(
          id: d.id, name: d.name, rssi: d.rssi, manufacturerData: d.manufacturerData,
          services: shortServices(d),
          isNazaha: NzBeacon.parse(d) != null,
        ),
        onBeacon: widget.controller.handleBeacon,
      );
    }
    // Rebuild every second so devices that stopped advertising age out.
    _tick = Timer.periodic(const Duration(seconds: 1), (_) => _onRadar());
  }

  void _onRadar() {
    final now = DateTime.now();
    if (now.difference(_lastPaint) < const Duration(milliseconds: 400)) return;
    _lastPaint = now;
    setState(() {});
  }

  @override
  void dispose() {
    _tick?.cancel();
    _radar.removeListener(_onRadar);
    if (widget.startScan) {
      widget.controller.resumeBeaconScan();
    }
    super.dispose();
  }

  Future<void> _ignoreNow() async {
    final ok = await confirm(
      context,
      'حفظ أجهزة القاعة',
      'اعملها والقاعة فاضية قبل ما يدخل الطلاب. كل جهاز ظاهر هسا (جوالك، ساعتك، البروجكتر) ما رح يطلع بالقائمة بعدين.',
      ok: 'احفظ',
    );
    if (!ok) return;
    final n = _radar.ignoreCurrent();
    if (mounted) showInfo(context, n == 0 ? 'ما في أجهزة ظاهرة هسا' : 'انحفظ $n جهاز وما رح يطلعوا');
  }

  @override
  Widget build(BuildContext context) {
    final list = _held ?? _radar.visible();
    final suspicious = list.where((d) => d.suspicious).length;
    final close = list.where((d) => d.isClose).length;

    return Scaffold(
      appBar: AppBar(title: const Text('كاشف الأجهزة'), actions: [
        PopupMenuButton<String>(
          icon: const Icon(Icons.more_vert),
          color: Colors.white,
          onSelected: (v) {
            if (v == 'ignore') _ignoreNow();
            if (v == 'reset') _radar.clearIgnored();
          },
          itemBuilder: (_) => [
            const PopupMenuItem(value: 'ignore', child: Text('القاعة فاضية: احفظ أجهزتها')),
            if (_radar.ignoredCount > 0)
              PopupMenuItem(value: 'reset', child: Text('رجّع الأجهزة المحفوظة (${_radar.ignoredCount})')),
          ],
        ),
      ]),
      body: SafeArea(
        child: Listener(
          onPointerDown: (_) => _held = list,
          onPointerUp: (_) => _held = null,
          onPointerCancel: (_) => _held = null,
          child: ListView(padding: const EdgeInsets.fromLTRB(16, 8, 16, 24), children: [
            ValueListenableBuilder<ScanHealth>(
              valueListenable: _health,
              builder: (_, health, __) => ScanHealthNotice(health),
            ),
            NzCard(
              borderColor: suspicious > 0 ? Nz.amber : null,
              child: Row(children: [
                _Radar(color: suspicious > 0 ? Nz.amber : Nz.green),
                const SizedBox(width: 16),
                Expanded(
                  child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
                    Text(
                      list.isEmpty ? 'ما ظهر أي جهاز' : '${list.length} جهاز غير جوالات نزاهة',
                      style: const TextStyle(fontSize: 18, fontWeight: FontWeight.w800),
                    ),
                    const SizedBox(height: 4),
                    Text(
                      list.isEmpty
                          ? 'هاد مش دليل إن القاعة نظيفة، كمّل تفتيش بالعين'
                          : '$suspicious منها جوال أو سماعة أو ساعة · $close قريب منك',
                      style: const TextStyle(color: Nz.muted, fontSize: 13.5),
                    ),
                  ]),
                ),
              ]),
            ),
            const SizedBox(height: 12),
            SegmentedButton<RadarRange>(
              showSelectedIcon: false,
              segments: [for (final r in RadarRange.values) ButtonSegment(value: r, label: Text(r.label))],
              selected: {_radar.range},
              onSelectionChanged: (s) => setState(() => _radar.range = s.first),
            ),
            const SizedBox(height: 12),
            const _Tip(
              'المسافة تقريبية. '
              'اختار جهاز وامشِ بين المقاعد: كل ما تقرّب منه بتقوى الإشارة. '
              'القائمة دليل للتفتيش مش حكم: جوال الطالب اللي على نزاهة نفسه ممكن يطلع فيها، وفي جوالات وسماعات بتكون شغّالة وما بتطلع.',
            ),
            if (Platform.isIOS) ...[
              const SizedBox(height: 8),
              const _Tip('على الآيفون بعض أجهزة آبل ما بتظهر للتطبيقات. للنتيجة الأدق افحص بجوال أندرويد.'),
            ],
            const SizedBox(height: 14),
            _KnownStudents(widget.controller),
            for (final d in list)
              Padding(
                // An open tile menu must keep its own device when the list is sorted again.
                key: ValueKey(d.id),
                padding: const EdgeInsets.only(bottom: 10),
                child: _DeviceTile(
                  device: d,
                  onTrack: () => Navigator.of(context).push(MaterialPageRoute(
                    builder: (_) => DeviceFinderScreen(radar: _radar, deviceId: d.id),
                  )),
                  onIgnore: () => _radar.ignore(d.id),
                ),
              ),
          ]),
        ),
      ),
    );
  }
}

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
class _KnownStudents extends StatelessWidget {
  final ProctorController controller;
  const _KnownStudents(this.controller);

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

class _Tip extends StatelessWidget {
  final String text;
  const _Tip(this.text);
  @override
  Widget build(BuildContext context) => Row(crossAxisAlignment: CrossAxisAlignment.start, children: [
        const Padding(padding: EdgeInsets.only(top: 2), child: Icon(Icons.info_outline_rounded, size: 16, color: Nz.muted)),
        const SizedBox(width: 6),
        Expanded(child: Text(text, style: const TextStyle(color: Nz.muted, fontSize: 12.5, height: 1.45))),
      ]);
}

class _DeviceTile extends StatelessWidget {
  final RadarDevice device;
  final VoidCallback onTrack;
  final VoidCallback onIgnore;
  const _DeviceTile({required this.device, required this.onTrack, required this.onIgnore});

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
            _SignalBar(level: d.level, color: color),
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

class _SignalBar extends StatelessWidget {
  final double level;
  final Color color;
  const _SignalBar({required this.level, required this.color});
  @override
  Widget build(BuildContext context) => ClipRRect(
        borderRadius: BorderRadius.circular(4),
        child: LinearProgressIndicator(
          value: level, minHeight: 6, color: color, backgroundColor: Nz.border,
        ),
      );
}

class _Radar extends StatefulWidget {
  final Color color;
  const _Radar({required this.color});
  @override
  State<_Radar> createState() => _RadarState();
}

class _RadarState extends State<_Radar> with SingleTickerProviderStateMixin {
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

/// Hot/cold locator: ring size, colour and haptic rate all track proximity.
class DeviceFinderScreen extends StatefulWidget {
  final DeviceRadar radar;
  final String deviceId;
  const DeviceFinderScreen({super.key, required this.radar, required this.deviceId});
  @override
  State<DeviceFinderScreen> createState() => _DeviceFinderScreenState();
}

class _DeviceFinderScreenState extends State<DeviceFinderScreen> {
  Timer? _tick;
  DateTime _lastBuzz = DateTime(0);
  double? _closest; // strongest filtered signal so far

  @override
  void initState() {
    super.initState();
    widget.radar.addListener(_update);
    _tick = Timer.periodic(const Duration(milliseconds: 250), (_) => _update());
  }

  @override
  void dispose() {
    _tick?.cancel();
    widget.radar.removeListener(_update);
    super.dispose();
  }

  void _update() {
    final d = widget.radar.byId(widget.deviceId);
    if (d != null && widget.radar.isFresh(d)) {
      final live = d.signal.live;
      if (_closest == null || live > _closest!) _closest = live;
      // 1500 ms when far down to 150 ms when touching.
      final gap = Duration(milliseconds: (1500 - 1350 * d.liveLevel).round());
      final now = DateTime.now();
      if (d.liveLevel > 0.25 && now.difference(_lastBuzz) >= gap) {
        _lastBuzz = now;
        d.liveLevel > 0.7 ? HapticFeedback.heavyImpact() : HapticFeedback.selectionClick();
      }
    }
    setState(() {});
  }

  Future<void> _calibrate(RadarDevice d) async {
    final ok = await confirm(
      context,
      'معايرة المسافة',
      'حط الجهاز على بعد متر واحد منك بالضبط، بدون إشي بينكم، واستنى 6 ثواني. بعدها اضغط «عاير».',
      ok: 'عاير',
    );
    if (!ok || !mounted) return;
    final correction = widget.radar.isFresh(d) ? DistanceCalibration.correctionFor(d.signal) : null;
    if (correction == null) {
      showInfo(context, 'ما زبطت المعايرة. تأكد إن الجهاز على بعد متر وإشارته ظاهرة، وجرّب مرة ثانية.');
      return;
    }
    await DistanceCalibration.save(correction);
    _reset();
    if (mounted) showInfo(context, 'تمت المعايرة، والمسافات صارت مضبوطة على جوالك');
  }

  void _reset() {
    _closest = null;
    widget.radar.clearHeard();
  }

  static String _hint(double level) {
    if (level > 0.75) return 'سخن كثير! الجهاز جنبك';
    if (level > 0.5) return 'سخن… قرّبت';
    if (level > 0.3) return 'دافي';
    return 'بارد… بعيد';
  }

  @override
  Widget build(BuildContext context) {
    final d = widget.radar.byId(widget.deviceId);
    final lost = d == null || !widget.radar.isFresh(d);
    final level = lost ? 0.0 : d.liveLevel;
    final color = lost ? Nz.gray : Color.lerp(Nz.blue, Nz.red, level)!;

    return Scaffold(
      appBar: AppBar(title: Text(d?.title ?? 'تتبّع جهاز'), actions: [
        PopupMenuButton<String>(
          icon: const Icon(Icons.more_vert),
          color: Colors.white,
          onSelected: (v) async {
            if (v == 'calibrate' && d != null) await _calibrate(d);
            if (v == 'reset') {
              await DistanceCalibration.save(0);
              _reset();
            }
          },
          itemBuilder: (_) => [
            if (!lost) const PopupMenuItem(value: 'calibrate', child: Text('عاير المسافة على بعد متر')),
            if (DistanceCalibration.isSet) const PopupMenuItem(value: 'reset', child: Text('إلغاء المعايرة')),
          ],
        ),
      ]),
      body: SafeArea(
        child: FillColumn(children: [
          const Text(
            'امشِ ببطء بين المقاعد ووقّف شوي عند كل صف. الرقم بيحتاج ثانيتين ليلحقك.',
            textAlign: TextAlign.center,
            style: TextStyle(color: Nz.muted, fontSize: 14, height: 1.5),
          ),
          const Spacer(),
          AnimatedContainer(
            duration: const Duration(milliseconds: 300),
            width: 150 + 110 * level, height: 150 + 110 * level,
            decoration: BoxDecoration(
              shape: BoxShape.circle,
              color: color.withValues(alpha: 0.10 + 0.25 * level),
              border: Border.all(color: color, width: 6),
            ),
            alignment: Alignment.center,
            child: lost
                ? const Icon(Icons.location_searching_rounded, size: 44, color: Nz.gray)
                : FittedBox(
                    fit: BoxFit.scaleDown,
                    child: Column(mainAxisSize: MainAxisSize.min, children: [
                      Text(
                        Distance.number(d.signal.live),
                        textDirection: TextDirection.ltr,
                        style: TextStyle(fontSize: 46, height: 1.1, fontWeight: FontWeight.w800, color: color),
                      ),
                      Text('متر تقريباً', style: TextStyle(fontSize: 14, fontWeight: FontWeight.w600, color: color)),
                    ]),
                  ),
          ),
          const SizedBox(height: 22),
          Text(lost ? 'اختفت الإشارة' : _hint(level), style: TextStyle(fontSize: 22, fontWeight: FontWeight.w800, color: color)),
          const SizedBox(height: 8),
          if (lost)
            const Text(
              'ممكن انطفى، أو غيّر عنوانه، أو بعدت عنه كثير. ارجع للقائمة واختاره من جديد.',
              textAlign: TextAlign.center,
              style: TextStyle(color: Nz.muted, height: 1.5),
            )
          else
            Text(
              switch (d.signal.trend) {
                Trend.closer => 'عم تقرّب منه',
                Trend.away => 'عم تبعد عنه',
                Trend.still => _closest == null ? 'وقّف شوي' : 'أقرب نقطة وصلتها: ${Distance.text(_closest!)}',
              },
              style: const TextStyle(color: Nz.muted, fontSize: 15),
            ),
          const Spacer(),
          SecondaryButton('رجوع للقائمة', onPressed: () => Navigator.of(context).pop()),
        ]),
      ),
    );
  }
}
