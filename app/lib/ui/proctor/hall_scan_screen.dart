import 'dart:async';
import 'dart:io';

import 'package:flutter/foundation.dart';
import 'package:flutter/material.dart';

import '../../core/ble.dart';
import '../../core/device_radar.dart';
import '../../core/proctor_controller.dart';
import '../../l10n/l10n.dart';
import '../theme.dart';
import '../widgets.dart';
import 'device_finder_screen.dart';
import 'hall_scan_widgets.dart';

export 'device_finder_screen.dart';
export 'hall_scan_widgets.dart';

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
      tr.hallSaveTitle,
      tr.hallSaveBody,
      ok: tr.saveNow,
    );
    if (!ok) return;
    final n = _radar.ignoreCurrent();
    if (mounted) showInfo(context, n == 0 ? tr.hallNoDevicesNow : tr.hallSavedCount(n));
  }

  @override
  Widget build(BuildContext context) {
    final list = _held ?? _radar.visible();
    final suspicious = list.where((d) => d.suspicious).length;
    final close = list.where((d) => d.isClose).length;

    return Scaffold(
      appBar: AppBar(title: Text(tr.deviceFinder), actions: [
        PopupMenuButton<String>(
          icon: const Icon(Icons.more_vert),
          color: Colors.white,
          onSelected: (v) {
            if (v == 'ignore') _ignoreNow();
            if (v == 'reset') _radar.clearIgnored();
          },
          itemBuilder: (_) => [
            PopupMenuItem(value: 'ignore', child: Text(tr.hallEmptySave)),
            if (_radar.ignoredCount > 0)
              PopupMenuItem(value: 'reset', child: Text(tr.hallRestoreSaved(_radar.ignoredCount))),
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
                Radar(color: suspicious > 0 ? Nz.amber : Nz.green),
                const SizedBox(width: 16),
                Expanded(
                  child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
                    Text(
                      list.isEmpty ? tr.hallNoneFound : tr.hallDevicesFound(list.length),
                      style: const TextStyle(fontSize: 18, fontWeight: FontWeight.w800),
                    ),
                    const SizedBox(height: 4),
                    Text(
                      list.isEmpty
                          ? tr.hallNotProof
                          : tr.hallSuspiciousClose(suspicious, close),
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
            ScanTip(
              tr.hallTip,
            ),
            if (Platform.isIOS) ...[
              const SizedBox(height: 8),
              ScanTip(tr.hallIphoneTip),
            ],
            const SizedBox(height: 14),
            KnownStudents(widget.controller),
            for (final d in list)
              Padding(
                // An open tile menu must keep its own device when the list is sorted again.
                key: ValueKey(d.id),
                padding: const EdgeInsets.only(bottom: 10),
                child: DeviceTile(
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
