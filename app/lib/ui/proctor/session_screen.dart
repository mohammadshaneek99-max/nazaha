import 'dart:io';

import 'package:flutter/material.dart';
import 'package:permission_handler/permission_handler.dart';

import '../../core/api.dart';
import '../../core/session_store.dart';
import '../../core/proctor_controller.dart';
import '../theme.dart';
import '../widgets.dart';
import '../../main.dart';
import 'hall_scan_screen.dart';
import 'live_view.dart';
import 'scan_screen.dart';

/// جلسة القاعة: قبل البدء (عدّاد المسح + زرّان) ← أثناء الامتحان ← انتهى.
class SessionScreen extends StatefulWidget {
  final String sessionId;
  const SessionScreen({super.key, required this.sessionId});
  @override
  State<SessionScreen> createState() => _SessionScreenState();
}

class _SessionScreenState extends State<SessionScreen> {
  late final ProctorController _c = ProctorController(widget.sessionId);
  bool _busy = false;
  bool _acting = false; // كبسة ثانية وقت ما الأولى لسه شغّالة بتنهمل

  @override
  void initState() {
    super.initState();
    _c.addListener(_onChange);
    _askBluetooth().whenComplete(_c.start);
  }

  /// المراقب يحتاج البلوتوث للإعلان عن الجلسة والتقاط نبضات الطلاب وفحص الأجهزة.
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

  bool _leaving = false;

  void _onChange() {
    if (_c.authLost && !_leaving) {
      _leaving = true;
      signOutToLogin();
      return;
    }
    if (mounted) setState(() {});
  }

  Future<void> _start() async {
    final n = _c.students.length;
    final ok = await confirm(context, 'بدء الامتحان', 'سيبدأ الوقت الآن لـ $n طالب، وأي خروج من نزاهة بيتسجّل عندك.', ok: 'ابدأ');
    if (!ok) return;
    setState(() => _busy = true);
    try {
      await _c.startExam();
    } catch (e) {
      if (mounted) showError(context, e);
    } finally {
      if (mounted) setState(() => _busy = false);
    }
  }

  /// الحساب التجريبي بس: طلاب وهميين (لحد 40) عشان العرض يبين قاعة مليانة.
  bool get _isDemo => SessionStore.instance.current?.account.institutionCode == 'demo';

  Future<void> _addBots() async {
    if (_acting) return;
    final n = await showDialog<int>(
      context: context,
      builder: (c) => SimpleDialog(title: const Text('إضافة بوت'), children: [
        for (final v in [1, 5, 10, 40])
          SimpleDialogOption(onPressed: () => Navigator.pop(c, v), child: Text(v == 1 ? 'بوت واحد' : v == 40 ? 'كمّل لـ 40 بوت' : '$v بوتات')),
      ]),
    );
    if (n == null) return;
    _acting = true;
    try {
      final r = await Api.instance.rpc('nz_demo_add_bots', {
        'p_token': SessionStore.instance.current!.token,
        'p_session_id': widget.sessionId,
        'p_count': n,
      });
      await _c.refresh();
      if (mounted) showInfo(context, 'صار في ${(r as Map)['bots']} بوت بالقاعة');
    } catch (e) {
      if (mounted) showError(context, e);
    } finally {
      _acting = false;
    }
  }

  Future<void> _manual() async {
    if (_acting) return;
    final num = TextEditingController();
    final code = TextEditingController();
    final ok = await showDialog<bool>(
      context: context,
      builder: (c) => AlertDialog(
        title: const Text('تسجيل بالرمز اليدوي'),
        content: Column(mainAxisSize: MainAxisSize.min, children: [
          const Text('اطلب من الطالب الضغط مطولاً على رمز QR ليظهر الرمز.', style: TextStyle(color: Nz.muted, fontSize: 13)),
          const SizedBox(height: 12),
          TextField(controller: num, keyboardType: TextInputType.number, decoration: const InputDecoration(labelText: 'الرقم الجامعي')),
          const SizedBox(height: 8),
          TextField(controller: code, keyboardType: TextInputType.number, maxLength: 6, decoration: const InputDecoration(labelText: 'الرمز (6 أرقام)')),
        ]),
        actions: [
          TextButton(onPressed: () => Navigator.pop(c, false), child: const Text('إلغاء')),
          FilledButton(onPressed: () => Navigator.pop(c, true), child: const Text('تسجيل')),
        ],
      ),
    );
    if (ok != true || !mounted) return;
    _acting = true;
    try {
      final r = await _c.checkinManual(num.text.trim(), code.text.trim());
      if (!mounted) return;
      await Navigator.of(context).push(MaterialPageRoute(builder: (_) => StudentFoundScreen(controller: _c, student: r)));
    } catch (e) {
      if (mounted) showError(context, e);
    } finally {
      _acting = false;
    }
  }

  Future<void> _noDevice() async {
    if (_acting) return;
    final num = TextEditingController();
    String reason = 'بطارية ضعيفة';
    final ok = await showDialog<bool>(
      context: context,
      builder: (c) => StatefulBuilder(
        builder: (c, set) => AlertDialog(
          title: const Text('طالب بلا جهاز'),
          content: Column(mainAxisSize: MainAxisSize.min, crossAxisAlignment: CrossAxisAlignment.start, children: [
            TextField(controller: num, keyboardType: TextInputType.number, decoration: const InputDecoration(labelText: 'الرقم الجامعي')),
            const SizedBox(height: 12),
            for (final r in ['بطارية ضعيفة', 'لا يملك هاتفاً', 'الهاتف معطّل'])
              RadioListTile<String>(
                contentPadding: EdgeInsets.zero, dense: true, value: r, groupValue: reason,
                title: Text(r), onChanged: (v) => set(() => reason = v!),
              ),
            const Text('ضع هاتفه مطفأً على طاولة المراقب وأجرِ له فحصاً.', style: TextStyle(color: Nz.muted, fontSize: 12.5)),
          ]),
          actions: [
            TextButton(onPressed: () => Navigator.pop(c, false), child: const Text('إلغاء')),
            FilledButton(onPressed: () => Navigator.pop(c, true), child: const Text('تسجيل')),
          ],
        ),
      ),
    );
    if (ok != true) return;
    _acting = true;
    try {
      await _c.markNoDevice(num.text.trim(), reason);
      if (mounted) showInfo(context, 'تم التسجيل');
    } catch (e) {
      if (mounted) showError(context, e);
    } finally {
      _acting = false;
    }
  }

  Future<void> _end() async {
    if (_acting) return;
    final ok = await confirm(context, 'إنهاء الامتحان', 'سينتهي الامتحان لكل الطلاب الآن وتتوقف المراقبة.', ok: 'إنهاء', danger: true);
    if (!ok) return;
    _acting = true;
    try {
      await _c.endExam();
    } catch (e) {
      if (mounted) showError(context, e);
    } finally {
      _acting = false;
    }
  }

  Future<void> _extend() async {
    if (_acting) return;
    final m = await showDialog<int>(
      context: context,
      builder: (c) => SimpleDialog(title: const Text('تمديد الوقت'), children: [
        for (final v in [5, 10, 15, 30]) SimpleDialogOption(onPressed: () => Navigator.pop(c, v), child: Text('$v دقائق')),
      ]),
    );
    if (m == null) return;
    _acting = true;
    try {
      await _c.extend(m);
    } catch (e) {
      if (mounted) showError(context, e);
    } finally {
      _acting = false;
    }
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
                  Text(_c.lastError!, textAlign: TextAlign.center),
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
        if (_isDemo && s.status != 'ended') const PopupMenuItem(value: 'bots', child: Text('إضافة بوت (تجريبي)')),
        if (s.status != 'ended') const PopupMenuItem(value: 'manual', child: Text('تسجيل بالرمز اليدوي')),
        if (s.status != 'ended') const PopupMenuItem(value: 'nodevice', child: Text('طالب بلا جهاز')),
        if (s.status == 'running') const PopupMenuItem(value: 'extend', child: Text('تمديد الوقت')),
        PopupMenuItem(enabled: false, child: Text('رمز الانضمام: ${s.joinCode}', style: const TextStyle(color: Nz.muted))),
        if (s.status != 'ended') const PopupMenuItem(value: 'end', child: Text('إنهاء الجلسة', style: TextStyle(color: Nz.red))),
      ],
    );

    return Scaffold(
      appBar: AppBar(title: Text(s.title), actions: [
        if (!_c.online) const Padding(padding: EdgeInsets.all(12), child: Icon(Icons.wifi_off, color: Nz.amber, size: 20)),
        if (s.status != 'ended')
          IconButton(
            tooltip: 'كاشف الأجهزة',
            icon: const Icon(Icons.radar_rounded),
            onPressed: () => Navigator.of(context).push(MaterialPageRoute(builder: (_) => HallScanScreen(controller: _c))),
          ),
        menu,
      ]),
      body: SafeArea(
        child: switch (s.status) {
          'running' => Column(children: [
              Expanded(child: LiveView(controller: _c)),
              Padding(
                padding: const EdgeInsets.fromLTRB(16, 4, 16, 12),
                child: SecondaryButton('إنهاء الامتحان', icon: Icons.stop_circle_outlined, color: Nz.red, onPressed: _end),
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
