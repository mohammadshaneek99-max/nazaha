import 'dart:async';
import 'dart:math' as math;

import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:sensors_plus/sensors_plus.dart';

import '../../core/ble.dart';
import '../../core/proctor_controller.dart';
import '../theme.dart';
import '../widgets.dart';

/// فحص الأجهزة: المراقب يمرّر هاتفه من الكتف إلى الركبة.
/// يجمع حساسين:
///  1) المغناطيسي: كل هاتف/سماعة فيه مغناطيس (حتى لو مطفأ). يُقاس الفرق عن قراءة المعايرة.
///  2) البلوتوث: أي جهاز قريب جداً (إشارة قوية) ليس من أجهزة نزاهة.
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
  // عتبات قابلة للمعايرة في القاعة الحقيقية
  static const double magThreshold = 35; // µT فوق قراءة المعايرة
  static const int bleCloseRssi = -50;   // dBm: أقرب من ~20-30 سم تقريباً

  StreamSubscription<MagnetometerEvent>? _magSub;
  final List<double> _calib = [];
  double? _baseline;
  double _current = 0;   // الفرق الحالي (منعّم)
  double _peak = 0;      // أعلى فرق خلال الفحص
  final Map<String, int> _bleClose = {}; // جهاز غريب قريب -> أقوى إشارة
  bool _detected = false;
  bool _saving = false;
  DateTime? _lastBuzz;

  @override
  void initState() {
    super.initState();
    _magSub = magnetometerEventStream(samplingPeriod: SensorInterval.gameInterval).listen(_onMag, onError: (_) {});
    BleService.instance.startScan(onDevice: (d) {
      if (d.rssi < bleCloseRssi) return;
      if (NzBeacon.parse(d) != null) return; // أجهزة نزاهة (هاتف الطالب المقفول أو مراقب آخر)
      if (_baseline == null) return; // لا نحسب ما ظهر قبل بدء الفحص
      _bleClose[d.id] = math.max(_bleClose[d.id] ?? -200, d.rssi);
      if (!_detected) _flag();
    });
  }

  @override
  void dispose() {
    _magSub?.cancel();
    BleService.instance.stopScan();
    widget.controller.resumeBeaconScan();
    super.dispose();
  }

  void _onMag(MagnetometerEvent e) {
    final mag = math.sqrt(e.x * e.x + e.y * e.y + e.z * e.z);
    if (_baseline == null) {
      _calib.add(mag);
      if (_calib.length >= 40) {
        // وسيط قراءات أول ثانيتين تقريباً = المجال الطبيعي للقاعة
        final s = [..._calib]..sort();
        _baseline = s[s.length ~/ 2];
        HapticFeedback.lightImpact();
      }
      if (mounted) setState(() {});
      return;
    }
    final diff = (mag - _baseline!).abs();
    _current = _current * 0.6 + diff * 0.4;
    if (_current > _peak) _peak = _current;
    if (_current > magThreshold && !_detected) _flag();
    if (_current > magThreshold * 0.6) _buzz();
    if (mounted) setState(() {});
  }

  void _flag() {
    _detected = true;
    HapticFeedback.heavyImpact();
    if (mounted) setState(() {});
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
    final calibrating = _baseline == null;
    final level = (_current / magThreshold).clamp(0.0, 1.0);
    final color = _detected
        ? Nz.red
        : Color.lerp(Nz.green, Nz.amber, level) ?? Nz.green;

    return Scaffold(
      appBar: AppBar(title: Text('${widget.name}${widget.seat != null ? ' · ${widget.seat}' : ''}')),
      body: SafeArea(
        child: Padding(
          padding: const EdgeInsets.all(24),
          child: Column(children: [
            Text(
              calibrating ? 'ثبّت الهاتف بعيداً عن الطالب للمعايرة...' : 'مرّر الهاتف من الكتف إلى الركبة',
              style: const TextStyle(color: Nz.muted, fontSize: 15),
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
                  if (_bleClose.isNotEmpty) 'بلوتوث: ${_bleClose.length} جهاز غير مسجّل',
                ].join(' · '),
                style: const TextStyle(color: Nz.red),
              ),
            const Spacer(),
            PrimaryButton('تم', busy: _saving, onPressed: calibrating ? null : () => _finish(_detected)),
            if (_detected)
              TextButton(
                onPressed: _saving ? null : () => _finish(false),
                child: const Text('لا يوجد شيء (إنذار خاطئ)', style: TextStyle(color: Nz.muted)),
              ),
          ]),
        ),
      ),
    );
  }
}
