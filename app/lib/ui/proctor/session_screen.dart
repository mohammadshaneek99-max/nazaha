import 'dart:io';

import 'package:flutter/material.dart';
import 'package:permission_handler/permission_handler.dart';

import '../../core/api.dart';
import '../../core/proctor_controller.dart';
import '../../core/session_store.dart';
import '../../main.dart';
import '../theme.dart';
import '../widgets.dart';
import 'hall_scan_screen.dart';
import 'live_view.dart';
import 'no_device_screen.dart';
import 'scan_screen.dart';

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
    } catch (_) {}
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
    if (mounted) setState(() {});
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
    final ok = await confirm(context, 'بدء الامتحان', 'سيبدأ الوقت الآن لـ $n طالب، وأي خروج من نزاهة بيتسجّل عندك.', ok: 'ابدأ');
    if (ok && mounted) await _run(_c.startExam, showProgress: true);
  }

  /// Demo institution only: fills the hall with up to 40 simulated students.
  bool get _isDemo => SessionStore.instance.current?.account.institutionCode == 'demo';

  Future<void> _addBots() async {
    if (_acting) return;
    final n = await showDialog<int>(
      context: context,
      builder: (c) => SimpleDialog(title: const Text('إضافة بوت'), children: [
        for (final (v, label) in const [(1, 'بوت واحد'), (5, '5 بوتات'), (10, '10 بوتات'), (40, 'كمّل لـ 40 بوت')])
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
      if (mounted) showInfo(context, 'صار في ${(r as Map)['bots']} بوت بالقاعة');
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
        title: const Text('تسجيل بالرمز اليدوي'),
        content: Column(mainAxisSize: MainAxisSize.min, children: [
          const Text('اطلب من الطالب الضغط مطولاً على رمز QR ليظهر الرمز.', style: TextStyle(color: Nz.muted, fontSize: 13)),
          const SizedBox(height: 12),
          TextField(onChanged: (v) => number = v, keyboardType: TextInputType.number, decoration: const InputDecoration(labelText: 'الرقم الجامعي')),
          const SizedBox(height: 8),
          TextField(onChanged: (v) => code = v, keyboardType: TextInputType.number, maxLength: 6, decoration: const InputDecoration(labelText: 'الرمز (6 أرقام)')),
        ]),
        actions: [
          TextButton(onPressed: () => Navigator.pop(c, false), child: const Text('إلغاء')),
          FilledButton(onPressed: () => Navigator.pop(c, true), child: const Text('تسجيل')),
        ],
      ),
    );
    if (ok != true) return;
    await _run(() async {
      final r = await _c.checkinManual(number.trim(), code.trim());
      if (mounted) await showScanResult(context, _c, r);
    });
  }

  void _noDevice() => Navigator.of(context).push(MaterialPageRoute(builder: (_) => NoDeviceScreen(controller: _c)));

  Future<void> _end() async {
    if (_acting) return;
    // A recorded violation is red too, but it was decided.
    final open = _c.students.where((s) => s.status != 'violation' && StatusInfo.of(s.status).red).length;
    final ok = await confirm(
      context,
      'إنهاء الامتحان',
      open == 0
          ? 'سينتهي الامتحان لكل الطلاب الآن وتتوقف المراقبة.'
          : 'في $open طالب عليهم تنبيه أحمر بدون قرار. إذا أنهيت هلأ، بينكتب بالمحضر «تنبيه بلا قرار».',
      ok: 'إنهاء',
      danger: true,
    );
    if (ok && mounted) await _run(_c.endExam, showProgress: true);
  }

  Future<void> _extend() async {
    if (_acting) return;
    final m = await showDialog<int>(
      context: context,
      builder: (c) => SimpleDialog(title: const Text('تمديد الوقت'), children: [
        for (final v in [5, 10, 15, 30])
          SimpleDialogOption(onPressed: () => Navigator.pop(c, v), child: Text(v > 10 ? '$v دقيقة' : '$v دقائق')),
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
                  TextButton(onPressed: _c.refresh, child: const Text('حاول مرة ثانية')),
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
          case 'end': _end();
        }
      },
      itemBuilder: (_) => [
        if (s.status == 'running') const PopupMenuItem(value: 'scan', child: Text('مسح طالب متأخر')),
        if (_isDemo) const PopupMenuItem(value: 'bots', child: Text('إضافة بوت (تجريبي)')),
        const PopupMenuItem(value: 'manual', child: Text('تسجيل بالرمز اليدوي')),
        const PopupMenuItem(value: 'nodevice', child: Text('طالب بلا جهاز')),
        if (s.status == 'running') const PopupMenuItem(value: 'extend', child: Text('تمديد الوقت')),
        PopupMenuItem(enabled: false, child: Text('رمز الانضمام: ${s.joinCode}', style: const TextStyle(color: Nz.muted))),
        const PopupMenuItem(value: 'end', child: Text('إنهاء الجلسة', style: TextStyle(color: Nz.red))),
      ],
    );

    return Scaffold(
      appBar: AppBar(title: Text(s.title), actions: [
        if (!_c.online) const Padding(padding: EdgeInsets.all(12), child: Icon(Icons.wifi_off, color: Nz.amber, size: 20, semanticLabel: 'لا يوجد اتصال')),
        if (s.status != 'ended') ...[
          IconButton(
            tooltip: 'كاشف الأجهزة',
            icon: const Icon(Icons.radar_rounded),
            onPressed: () => Navigator.of(context).push(MaterialPageRoute(builder: (_) => HallScanScreen(controller: _c))),
          ),
          menu,
        ],
      ]),
      body: SafeArea(
        child: switch (s.status) {
          'running' => Column(children: [
              Expanded(child: LiveView(controller: _c)),
              Padding(
                padding: const EdgeInsets.fromLTRB(16, 4, 16, 12),
                child: SecondaryButton('إنهاء الامتحان', icon: Icons.stop_circle_outlined, color: Nz.red, busy: _busy, onPressed: _end),
              ),
            ]),
          'ended' => _Ended(controller: _c),
          _ => _Preparing(controller: _c, busy: _busy, onStart: _start),
        },
      ),
    );
  }
}

class _Preparing extends StatelessWidget {
  final ProctorController controller;
  final bool busy;
  final VoidCallback onStart;
  const _Preparing({required this.controller, required this.busy, required this.onStart});

  @override
  Widget build(BuildContext context) {
    final n = controller.students.length;
    final red = controller.redCount;
    return Padding(
      padding: const EdgeInsets.all(24),
      child: Column(children: [
        const Spacer(),
        Text('$n', style: const TextStyle(fontSize: 72, fontWeight: FontWeight.w700, color: Nz.navy, height: 1)),
        const SizedBox(height: 8),
        const Text('تم المسح', style: TextStyle(color: Nz.muted, fontSize: 16)),
        if (red > 0) ...[
          const SizedBox(height: 12),
          Text('$red بحاجة لمراجعة', style: const TextStyle(color: Nz.red, fontWeight: FontWeight.w600)),
        ],
        const Spacer(),
        PrimaryButton('مسح طالب', icon: Icons.qr_code_scanner, onPressed: () {
          Navigator.of(context).push(MaterialPageRoute(builder: (_) => ScanScreen(controller: controller)));
        }),
        const SizedBox(height: 10),
        SecondaryButton('ابدأ الامتحان', busy: busy, onPressed: n == 0 ? null : onStart),
      ]),
    );
  }
}

class _Ended extends StatelessWidget {
  final ProctorController controller;
  const _Ended({required this.controller});

  @override
  Widget build(BuildContext context) {
    final total = controller.students.length;
    final v = controller.students.where((s) => s.violation).length;
    return Padding(
      padding: const EdgeInsets.all(24),
      child: Column(children: [
        const Spacer(),
        const Icon(Icons.task_alt, size: 64, color: Nz.green),
        const SizedBox(height: 16),
        const Text('انتهى الامتحان', style: TextStyle(fontSize: 24, fontWeight: FontWeight.w700)),
        const SizedBox(height: 8),
        Text('$total طالب · $v مخالفة مسجّلة', style: const TextStyle(color: Nz.muted)),
        const SizedBox(height: 4),
        const Text('توقفت المراقبة وانحفظ سجل الامتحان', style: TextStyle(color: Nz.muted)),
        const Spacer(),
        PrimaryButton('العودة', onPressed: () => Navigator.of(context).pop()),
      ]),
    );
  }
}
