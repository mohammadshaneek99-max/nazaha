import 'dart:async';

import 'package:flutter/material.dart';
import 'package:flutter/services.dart';

import '../../core/device_radar.dart';
import '../../core/distance_calibration.dart';
import '../../core/signal.dart';
import '../theme.dart';
import '../widgets.dart';
import 'hall_scan_widgets.dart';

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
