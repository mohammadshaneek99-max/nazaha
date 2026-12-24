import 'package:flutter/material.dart';
import 'package:permission_handler/permission_handler.dart';

import '../../core/api.dart';
import '../../core/ble.dart';
import '../../core/lock_bridge.dart';
import '../../core/session_store.dart';
import '../theme.dart';
import '../widgets.dart';

/// What the proctor's own phone needs before the hall fills: a connection, alerts that reach him,
/// and Bluetooth for the phones that lose their connection.
class ReadyCheck extends StatefulWidget {
  const ReadyCheck({super.key});
  @override
  State<ReadyCheck> createState() => _ReadyCheckState();
}

class _ReadyCheckState extends State<ReadyCheck> with WidgetsBindingObserver {
  bool? _server;
  int? _ms;
  bool? _notifications;

  @override
  void initState() {
    super.initState();
    WidgetsBinding.instance.addObserver(this);
    _run();
  }

  @override
  void dispose() {
    WidgetsBinding.instance.removeObserver(this);
    super.dispose();
  }

  @override
  void didChangeAppLifecycleState(AppLifecycleState state) {
    if (state == AppLifecycleState.resumed) _run(); // back from the settings app
  }

  Future<void> _run() async {
    setState(() => _server = null);
    final started = DateTime.now();
    bool server;
    try {
      await Api.instance.rpc('nz_app_config', const {}, const Duration(seconds: 6));
      server = true;
    } catch (_) {
      server = false;
    }
    final notifications = await Permission.notification.isGranted;
    if (!mounted) return;
    setState(() {
      _server = server;
      _ms = DateTime.now().difference(started).inMilliseconds;
      _notifications = notifications;
    });
  }

  @override
  Widget build(BuildContext context) {
    final slow = _server == true && (_ms ?? 0) > 2500;
    return ValueListenableBuilder<ScanHealth>(
      valueListenable: BleService.instance.scanHealth,
      builder: (_, health, __) {
        // Once everything works the details only add reading; they come back with the first problem.
        final ready = _server == true && !slow && _notifications == true && health == ScanHealth.running;
        return NzCard(
          padding: const EdgeInsets.fromLTRB(16, 12, 8, 8),
          child: Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
            Row(children: [
              if (ready) ...[
                const Icon(Icons.check_circle_outline, size: 20, color: Nz.green),
                const SizedBox(width: 10),
              ],
              Expanded(child: Text(ready ? 'جوالك جاهز للمراقبة' : 'جاهزية جوالك', style: const TextStyle(fontWeight: FontWeight.w700))),
              IconButton(tooltip: 'افحص من جديد', icon: const Icon(Icons.refresh, color: Nz.muted), onPressed: _run),
            ]),
            if (!ready) ...[
              _Line(
                ok: _server,
                label: switch (_server) {
                  null => 'جارٍ فحص الاتصال…',
                  false => 'لا يوجد اتصال بالسيرفر. بدون اتصال لا يمكن مسح الطلاب',
                  true => slow ? 'الاتصال بطيء. ابحث عن مكان إشارته أقوى' : 'الاتصال يعمل',
                },
                warn: slow,
              ),
              _Line(
                ok: _notifications,
                label: _notifications == false ? 'الإشعارات مطفأة. لن تصلك التنبيهات والشاشة مقفلة' : 'الإشعارات تعمل',
                action: _notifications == false ? openAppSettings : null,
              ),
              _Line(
                ok: health == ScanHealth.starting ? null : health == ScanHealth.running,
                label: switch (health) {
                  ScanHealth.running => 'البلوتوث يعمل',
                  ScanHealth.starting => 'جارٍ فحص البلوتوث…',
                  ScanHealth.radioOff => 'البلوتوث مطفأ. شغّله من إعدادات الجوال',
                  ScanHealth.noPermission => 'نزاهة ليس مسموحاً له باستخدام البلوتوث',
                  ScanHealth.locationOff => 'شغّل خدمة الموقع ليعمل البلوتوث',
                  _ => 'البلوتوث لا يعمل على هذا الجوال',
                },
                action: health == ScanHealth.noPermission ? openAppSettings : null,
              ),
            ],
            Align(
              alignment: AlignmentDirectional.centerStart,
              child: TextButton.icon(
                onPressed: () => LockBridge.instance.ring(quiet: SessionStore.instance.quietAlerts),
                icon: const Icon(Icons.volume_up_outlined),
                label: const Text('جرّب صوت التنبيه'),
              ),
            ),
          ]),
        );
      },
    );
  }
}

class _Line extends StatelessWidget {
  final bool? ok;
  final bool warn;
  final String label;
  final VoidCallback? action;
  const _Line({required this.ok, required this.label, this.warn = false, this.action});

  @override
  Widget build(BuildContext context) {
    final (icon, color) = switch (ok) {
      null => (Icons.hourglass_empty, Nz.muted),
      true => warn ? (Icons.error_outline, Nz.amber) : (Icons.check_circle_outline, Nz.green),
      false => (Icons.cancel_outlined, Nz.red),
    };
    return Padding(
      padding: const EdgeInsets.symmetric(vertical: 5),
      child: Row(children: [
        Icon(icon, size: 20, color: color),
        const SizedBox(width: 10),
        Expanded(child: Text(label, style: TextStyle(color: ok == false ? Nz.red : Nz.ink))),
        if (action != null) TextButton(onPressed: action, child: const Text('الإعدادات')),
      ]),
    );
  }
}
