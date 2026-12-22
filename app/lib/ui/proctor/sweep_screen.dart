import 'dart:async';
import 'dart:math' as math;

import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:sensors_plus/sensors_plus.dart';

import '../../core/ble.dart';
import '../../core/proctor_controller.dart';
import '../theme.dart';
import '../widgets.dart';
import 'hall_scan_screen.dart' show FillColumn, ScanHealthNotice;

/// Body sweep: the proctor passes the phone from shoulder to knee. Two signals:
///  1. Magnetometer delta from the calibration baseline (speakers carry magnets even when off).
///  2. Any very close Bluetooth device that is not a Nazaha beacon.
/// Phones without a magnetometer sweep with the second signal alone.
class SweepScreen extends StatefulWidget {
  final ProctorController controller;
  final String accountId;
  final String name;
  final String? seat;
  const SweepScreen({super.key, required this.controller, required this.accountId, required this.name, this.seat});
  @override
  State<SweepScreen> createState() => _SweepScreenState();
}

class _SweepScreenState extends State<SweepScreen> {
  // Tuned in a real hall; revisit if halls report false positives.
  static const double magThreshold = 35; // µT above baseline
  static const int bleCloseRssi = -50; // dBm, roughly 20–30 cm

  StreamSubscription<MagnetometerEvent>? _magSub;
  final List<double> _calib = [];
  double? _baseline;
  bool _noMagnetometer = false;
  double _current = 0;
  double _peak = 0;
  final Map<String, int> _bleClose = {}; // device id -> strongest RSSI
  bool _detected = false;
  bool _saving = false;
  DateTime? _lastBuzz;

  bool get _calibrating => _baseline == null && !_noMagnetometer;

  @override
  void initState() {
    super.initState();
    _magSub = magnetometerEventStream(samplingPeriod: SensorInterval.gameInterval).listen(
      _onMag,
      onError: (_) => setState(() => _noMagnetometer = true),
    );
    BleService.instance.startScan(
      onDevice: (d) {
        // iOS reports 127 when it could not measure the signal.
        if (_calibrating || d.rssi < bleCloseRssi || d.rssi >= 0) return;
        if (NzBeacon.parse(d) != null) return;
        _bleClose[d.id] = math.max(_bleClose[d.id] ?? d.rssi, d.rssi);
        if (!_detected) _flag();
      },
      onBeacon: widget.controller.handleBeacon,
    );
  }

  @override
  void dispose() {
    _magSub?.cancel();
    widget.controller.resumeBeaconScan();
    super.dispose();
  }

  void _onMag(MagnetometerEvent e) {
    final mag = math.sqrt(e.x * e.x + e.y * e.y + e.z * e.z);
    if (_baseline == null) {
      _calib.add(mag);
      if (_calib.length >= 40) {
        // Median of the first readings: the hall's own field.
        final s = [..._calib]..sort();
        _baseline = s[s.length ~/ 2];
        HapticFeedback.lightImpact();
      }
      setState(() {});
      return;
    }
    final diff = (mag - _baseline!).abs();
    _current = _current * 0.6 + diff * 0.4;
    if (_current > _peak) _peak = _current;
    if (_current > magThreshold && !_detected) _flag();
    if (_current > magThreshold * 0.6) _buzz();
    setState(() {});
  }

  void _flag() {
    HapticFeedback.heavyImpact();
    setState(() => _detected = true);
  }

  void _buzz() {
    final now = DateTime.now();
    if (_lastBuzz != null && now.difference(_lastBuzz!) < const Duration(milliseconds: 250)) return;
    _lastBuzz = now;
    HapticFeedback.selectionClick();
  }

  Future<void> _finish(bool detected) async {
    setState(() => _saving = true);
    try {
      await widget.controller.sweep(widget.accountId, detected ? 'detected' : 'clear', {
        'mag_peak': double.parse(_peak.toStringAsFixed(1)),
        'baseline': _baseline == null ? null : double.parse(_baseline!.toStringAsFixed(1)),
        'ble_close': _bleClose.length,
        'ble_best': _bleClose.isEmpty ? null : _bleClose.values.reduce(math.max),
      });
      if (mounted) Navigator.of(context).pop();
    } catch (e) {
      if (mounted) showError(context, e);
    } finally {
      if (mounted) setState(() => _saving = false);
    }
  }

  @override
  Widget build(BuildContext context) {
    final calibrating = _calibrating;
    final level = (_current / magThreshold).clamp(0.0, 1.0);
    final color = _detected ? Nz.red : Color.lerp(Nz.green, Nz.amber, level)!;

    return Scaffold(
      appBar: AppBar(title: Text('${widget.name}${widget.seat != null ? ' · ${widget.seat}' : ''}')),
      body: SafeArea(
        child: FillColumn(children: [
          ValueListenableBuilder<ScanHealth>(
            valueListenable: BleService.instance.scanHealth,
            builder: (_, health, __) => ScanHealthNotice(health),
          ),
          Text(
            calibrating ? 'ثبّت الهاتف بعيداً عن الطالب للمعايرة...' : 'مرّر الهاتف من الكتف إلى الركبة',
            style: const TextStyle(color: Nz.muted, fontSize: 15),
            textAlign: TextAlign.center,
          ),
          if (_noMagnetometer)
            const Text(
              'جوالك ما فيه حسّاس مغناطيس، فالفحص بيلقط الأجهزة الشغّالة بس.',
              style: TextStyle(color: Nz.amber, fontSize: 13.5),
              textAlign: TextAlign.center,
            ),
          const Spacer(),
          AnimatedContainer(
            duration: const Duration(milliseconds: 150),
            width: 240, height: 240,
            decoration: BoxDecoration(
              shape: BoxShape.circle,
              color: _detected ? Nz.red : color.withValues(alpha: 0.08 + level * 0.25),
              border: Border.all(color: calibrating ? Nz.border : color, width: 6),
            ),
            alignment: Alignment.center,
            child: calibrating
                ? const SizedBox(width: 36, height: 36, child: CircularProgressIndicator(strokeWidth: 3))
                : _detected
                    ? const Text('تم رصد جهاز', style: TextStyle(color: Colors.white, fontSize: 24, fontWeight: FontWeight.w700))
                    : Column(mainAxisSize: MainAxisSize.min, children: [
                        Text('${(level * 100).round()}٪', style: TextStyle(fontSize: 40, fontWeight: FontWeight.w700, color: color)),
                        const Text('قوة الإشارة', style: TextStyle(color: Nz.muted)),
                      ]),
          ),
          const SizedBox(height: 20),
          if (_detected)
            Text(
              [
                if (_peak > magThreshold) 'مغناطيسي ${_peak.toStringAsFixed(0)} µT',
                if (_bleClose.isNotEmpty) 'أجهزة قريبة منه: ${_bleClose.length}',
              ].join(' · '),
              style: const TextStyle(color: Nz.red),
            ),
          const Spacer(),
          PrimaryButton(_detected ? 'سجّل إنه معه جهاز' : 'تم', busy: _saving, onPressed: calibrating ? null : () => _finish(_detected)),
          if (_detected)
            TextButton(
              onPressed: _saving ? null : () => _finish(false),
              child: const Text('لا يوجد شيء (إنذار خاطئ)', style: TextStyle(color: Nz.muted)),
            ),
        ]),
      ),
    );
  }
}
