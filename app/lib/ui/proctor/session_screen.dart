import 'dart:io';

import 'package:flutter/material.dart';
import 'package:permission_handler/permission_handler.dart';

import '../../core/api.dart';
import '../../core/app_flow.dart';
import '../../core/client_log.dart';
import '../../core/proctor_controller.dart';
import '../../core/server_clock.dart';
import '../../core/session_store.dart';
import '../../l10n/l10n.dart';
import '../theme.dart';
import '../widgets.dart';
import 'hall_scan_screen.dart';
import 'live_view.dart';
import 'no_device_screen.dart';
import 'proctor_notices.dart';
import 'scan_screen.dart';
import 'session_stages.dart';

/// Hall session lifecycle: preparing → running → ended.
class SessionScreen extends StatefulWidget {
  final String sessionId;
  const SessionScreen({super.key, required this.sessionId});
  @override
  State<SessionScreen> createState() => _SessionScreenState();
}

class _SessionScreenState extends State<SessionScreen> {
  late final ProctorController _c = ProctorController(widget.sessionId);
  bool _acting = false; // one server call at a time
  bool _busy = false; // starting or ending: the button shows progress
  bool _leaving = false;

  @override
  void initState() {
    super.initState();
    _c.addListener(_onChange);
    SessionStore.instance.loadQuietAlerts().whenComplete(() {
      if (mounted) setState(() {});
    });
    _askBluetooth().whenComplete(() {
      // Left while the permission prompt was open: nothing would stop the controller.
      if (mounted) _c.start();
    });
  }

  /// Bluetooth carries the offline session beacon and student heartbeats.
  Future<void> _askBluetooth() async {
    try {
      if (Platform.isAndroid) {
        await [Permission.bluetoothScan, Permission.bluetoothAdvertise, Permission.bluetoothConnect, Permission.camera, Permission.notification].request();
      } else {
        await [Permission.bluetooth, Permission.camera, Permission.notification].request();
      }
    } catch (e) {
      // The readiness card and the scan screen each report what is still missing.
      ClientLog.once('proctor_permission_prompt', e);
    }
  }

  @override
  void dispose() {
    _c.removeListener(_onChange);
    _c.dispose();
    super.dispose();
  }

  void _onChange() {
    if (_c.authLost && !_leaving) {
      _leaving = true;
      signOutToLogin();
      return;
    }
    final session = _c.session;
    if (session?.status == 'ended') RecentSessions.remember(session!.id, session.title);
    if (mounted) setState(() {});
  }

  /// Leaving this screen stops the list, the alarm and the offline beacon on this phone.
  Future<void> _leaveRunning() async {
    final ok = await confirm(
      context,
      tr.leaveExamScreenTitle,
      tr.leaveExamScreenBody,
      ok: tr.leave,
      danger: true,
    );
    if (ok && mounted) Navigator.of(context).pop();
  }

  Future<void> _run(Future<void> Function() action, {bool showProgress = false}) async {
    if (_acting) return;
    _acting = true;
    if (showProgress) setState(() => _busy = true);
    try {
      await action();
    } catch (e) {
      if (mounted) showError(context, e);
    } finally {
      _acting = false;
      if (mounted && showProgress) setState(() => _busy = false);
    }
  }

  Future<void> _start() async {
    final n = _c.students.length;
    final notReady = _c.alertCount;
    final ok = await confirm(
      context,
      tr.startExamTitle,
      [
        tr.startExamBody(n),
        if (notReady > 0) tr.startExamNotReady(notReady),
      ].join('\n\n'),
      ok: tr.start,
    );
    if (ok && mounted) await _run(_c.startExam, showProgress: true);
  }

  /// Demo institution only: fills the hall with up to 40 simulated students.
  bool get _isDemo => SessionStore.instance.current?.account.institutionCode == 'demo';

  Future<void> _addBots() async {
    if (_acting) return;
    final n = await showDialog<int>(
      context: context,
      builder: (c) => SimpleDialog(title: Text(tr.addBots), children: [
        for (final (v, label) in [(1, tr.botsOne), (5, tr.botsFive), (10, tr.botsTen), (40, tr.botsFill)])
          SimpleDialogOption(onPressed: () => Navigator.pop(c, v), child: Text(label)),
      ]),
    );
    if (n == null) return;
    await _run(() async {
      final r = await Api.instance.rpc('nz_demo_add_bots', {
        'p_token': SessionStore.instance.current!.token,
        'p_session_id': widget.sessionId,
        'p_count': n,
      });
      await _c.refresh();
      if (mounted) showInfo(context, tr.botsNowInHall('${(r as Map)['bots']}'));
    });
  }

  Future<void> _manual() async {
    if (_acting) return;
    var number = '';
    var code = '';
    final ok = await showDialog<bool>(
      context: context,
      builder: (c) => AlertDialog(
        scrollable: true,
        title: Text(tr.manualCheckInTitle),
        content: Column(mainAxisSize: MainAxisSize.min, children: [
          Text(tr.manualCheckInHint, style: const TextStyle(color: Nz.muted, fontSize: 13)),
          const SizedBox(height: 12),
          TextField(onChanged: (v) => number = v, keyboardType: TextInputType.number, decoration: InputDecoration(labelText: tr.universityNumber)),
          const SizedBox(height: 8),
          TextField(onChanged: (v) => code = v, keyboardType: TextInputType.number, maxLength: 6, decoration: InputDecoration(labelText: tr.manualCode)),
        ]),
        actions: [
          TextButton(onPressed: () => Navigator.pop(c, false), child: Text(tr.cancel)),
          FilledButton(onPressed: () => Navigator.pop(c, true), child: Text(tr.checkInAction)),
        ],
      ),
    );
    if (ok != true) return;
    await _run(() async {
      final r = await _c.checkinManual(latinDigits(number.trim()), latinDigits(code.trim()));
      if (mounted) await showScanResult(context, _c, r);
    });
  }

  void _noDevice() => Navigator.of(context).push(MaterialPageRoute(builder: (_) => NoDeviceScreen(controller: _c)));

  Future<void> _end() async {
    if (_acting) return;
    final open = _c.undecidedCount;
    final left = ServerClock.remaining(_c.session?.endsAt);
    final early = _c.session?.status == 'running' && left.inMinutes >= 1;
    final ok = await confirm(
      context,
      tr.endForAllTitle,
      [
        if (early) tr.endMinutesLeft(left.inMinutes),
        open == 0
            ? tr.endNow
            : tr.endUndecided(open),
        tr.endNoUndo,
      ].join('\n\n'),
      ok: tr.endForAll,
      danger: true,
    );
    if (!ok || !mounted) return;
    // Ending early is rare and cannot be undone: ask once more.
    if (early && !await confirm(context, tr.areYouSure, tr.endEarlyBody, ok: tr.endForGood, danger: true)) return;
    if (mounted) await _run(_c.endExam, showProgress: true);
  }

  /// Emergency: every phone is let go and the session stays open, so the exam can go on by scanning again.
  Future<void> _releaseHall() async {
    if (_acting) return;
    final reason = await askReason(
      context,
      title: tr.releaseAll,
      body: tr.releaseAllBody,
      choices: [tr.releaseReasonFire, tr.releaseReasonMedical, tr.releaseReasonWrongHall],
      ok: tr.releasePhones,
      required: true,
      danger: true,
    );
    if (reason == null || !mounted) return;
    await _run(() async {
      final n = await _c.releaseHall(reason);
      if (mounted) showInfo(context, tr.releasedCount(n));
    });
  }

  Future<void> _extend() async {
    if (_acting) return;
    final m = await showDialog<int>(
      context: context,
      builder: (c) => SimpleDialog(title: Text(tr.extendTime), children: [
        for (final v in [5, 10, 15, 30])
          SimpleDialogOption(onPressed: () => Navigator.pop(c, v), child: Text(tr.minutesCount(v))),
      ]),
    );
    if (m != null) await _run(() => _c.extend(m));
  }

  @override
  Widget build(BuildContext context) {
    final s = _c.session;
    if (s == null) {
      return Scaffold(
        appBar: AppBar(),
        body: Center(
          child: _c.lastError == null
              ? const CircularProgressIndicator()
              : Column(mainAxisSize: MainAxisSize.min, children: [
                  Padding(
                    padding: const EdgeInsets.symmetric(horizontal: 24),
                    child: Text(_c.lastError!, textAlign: TextAlign.center),
                  ),
                  const SizedBox(height: 12),
                  TextButton(onPressed: _c.refresh, child: Text(tr.tryAgainAlt)),
                ]),
        ),
      );
    }

    final menu = PopupMenuButton<String>(
      icon: const Icon(Icons.more_vert),
      color: Colors.white,
      onSelected: (v) {
        switch (v) {
          case 'scan':
            Navigator.of(context).push(MaterialPageRoute(builder: (_) => ScanScreen(controller: _c)));
          case 'bots': _addBots();
          case 'manual': _manual();
          case 'nodevice': _noDevice();
          case 'extend': _extend();
          case 'release_all': _releaseHall();
          case 'quiet':
            SessionStore.instance.setQuietAlerts(!SessionStore.instance.quietAlerts);
            showInfo(context, SessionStore.instance.quietAlerts ? tr.alertsVibrateOnly : tr.alertsSoundBack);
          case 'end': _end();
        }
      },
      itemBuilder: (_) => [
        if (s.status == 'running') PopupMenuItem(value: 'scan', child: Text(tr.scanLateStudent)),
        if (_isDemo) PopupMenuItem(value: 'bots', child: Text(tr.addBotsDemo)),
        PopupMenuItem(value: 'manual', child: Text(tr.manualCheckInMenu)),
        PopupMenuItem(value: 'nodevice', child: Text(tr.studentNoPhone)),
        if (s.status == 'running') PopupMenuItem(value: 'extend', child: Text(tr.extendTime)),
        CheckedPopupMenuItem(value: 'quiet', checked: SessionStore.instance.quietAlerts, child: Text(tr.vibrateOnly)),
        PopupMenuItem(enabled: false, child: Text(tr.colleagueJoinCode(s.joinCode), style: const TextStyle(color: Nz.muted))),
        if (_c.canReleaseHall) PopupMenuItem(value: 'release_all', child: Text(tr.releaseAll, style: const TextStyle(color: Nz.red))),
        PopupMenuItem(value: 'end', child: Text(tr.endExam, style: const TextStyle(color: Nz.red))),
      ],
    );

    final running = s.status == 'running';
    return PopScope(
      canPop: !running,
      onPopInvokedWithResult: (didPop, _) {
        if (!didPop && running) _leaveRunning();
      },
      child: Scaffold(
      appBar: AppBar(title: Text(s.title), actions: [
        if (!_c.online) Padding(padding: const EdgeInsets.all(12), child: Icon(Icons.wifi_off, color: Nz.amber, size: 20, semanticLabel: tr.phoneOffline)),
        if (s.status != 'ended') ...[
          IconButton(
            tooltip: tr.deviceFinder,
            icon: const Icon(Icons.radar_rounded),
            onPressed: () => Navigator.of(context).push(MaterialPageRoute(builder: (_) => HallScanScreen(controller: _c))),
          ),
          menu,
        ],
      ]),
      body: SafeArea(
        child: Column(children: [
          if (_c.securityTest && s.status != 'ended') const SecurityTestStrip(),
          Expanded(
            child: switch (s.status) {
              'running' => Column(children: [
                  Expanded(child: LiveView(controller: _c, onExtend: _extend)),
                  Padding(
                    padding: const EdgeInsets.fromLTRB(16, 4, 16, 12),
                    child: SecondaryButton(tr.endExam, icon: Icons.stop_circle_outlined, color: Nz.red, busy: _busy, onPressed: _end),
                  ),
                ]),
              'ended' => EndedView(controller: _c),
              _ => PreparingView(controller: _c, busy: _busy, onStart: _start),
            },
          ),
        ]),
      ),
      ),
    );
  }
}

/// Sessions this phone saw end, so the proctor can return to decide open alerts.
/// The server accepts decisions for 30 minutes after the end.
abstract final class RecentSessions {
  static final Map<String, (String, DateTime)> _ended = {};

  static void remember(String id, String title) => _ended.putIfAbsent(id, () => (title, DateTime.now()));

  static List<(String, String)> get open {
    _ended.removeWhere((_, v) => DateTime.now().difference(v.$2) > const Duration(minutes: 30));
    return [for (final e in _ended.entries) (e.key, e.value.$1)];
  }
}
