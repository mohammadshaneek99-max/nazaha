import 'package:flutter/material.dart';
import 'package:permission_handler/permission_handler.dart';

import '../../core/lock_bridge.dart';
import '../../core/session_store.dart';
import '../../l10n/l10n.dart';
import '../theme.dart';
import '../widgets.dart';

/// Android's optional full lock: one button walks through the missing permissions one at a time.
class PermissionsScreen extends StatefulWidget {
  const PermissionsScreen({super.key});
  @override
  State<PermissionsScreen> createState() => _PermissionsScreenState();
}

class _Perm {
  final String key;
  final String label;
  final String hint;
  final IconData icon;
  bool granted = false;
  _Perm(this.key, this.label, this.hint, this.icon);
}

class _PermissionsScreenState extends State<PermissionsScreen> with WidgetsBindingObserver {
  final _perms = [
    _Perm('accessibility', tr.permAccessibility, tr.permAccessibilityHint, Icons.lock_outline),
    _Perm('overlay', tr.permOverlay, tr.permOverlayHint, Icons.layers_outlined),
    _Perm('dnd', tr.permDnd, tr.permDndHint, Icons.do_not_disturb_on_outlined),
    _Perm('calls', tr.permCalls, tr.permCallsHint, Icons.phone_disabled_outlined),
    _Perm('vpn', tr.permVpn, tr.permVpnHint, Icons.wifi_off_outlined),
    _Perm('device_admin', tr.permDeviceAdmin, tr.permDeviceAdminHint, Icons.admin_panel_settings_outlined),
    _Perm('battery', tr.permBattery, tr.permBatteryHint, Icons.battery_charging_full_outlined),
    _Perm('bluetooth', tr.permBluetooth, tr.permBluetoothHint, Icons.bluetooth),
    _Perm('notifications', tr.permNotifications, tr.permNotificationsHint, Icons.notifications_none),
  ];

  bool _busy = false;
  bool _callsAsked = false;

  /// Call blocking is optional.
  bool get _allDone => _perms.every((p) => p.granted || p.key == 'calls');

  static Map<String, String> get _disclosure => {
    'accessibility':
        tr.permAccessibilityDisclosure,
    'vpn':
        tr.permVpnDisclosure,
  };

  @override
  void initState() {
    super.initState();
    WidgetsBinding.instance.addObserver(this);
    _refresh();
  }

  @override
  void dispose() {
    WidgetsBinding.instance.removeObserver(this);
    super.dispose();
  }

  @override
  void didChangeAppLifecycleState(AppLifecycleState state) {
    if (state == AppLifecycleState.resumed) _refresh();
  }

  Future<bool> _runtime(String key, {bool request = false}) async {
    final list = key == 'bluetooth'
        ? [Permission.bluetoothAdvertise, Permission.bluetoothScan, Permission.bluetoothConnect]
        : [Permission.notification];
    if (request) {
      final answers = await list.request();
      // Refused for good: Android shows no prompt any more, only its settings can change it.
      if (answers.values.any((s) => s.isPermanentlyDenied)) await openAppSettings();
    }
    for (final p in list) {
      if (!(await p.status).isGranted) return false;
    }
    return true;
  }

  Future<void> _refresh() async {
    final native = await LockBridge.instance.permissions();
    for (final p in _perms) {
      if (p.key == 'bluetooth' || p.key == 'notifications') {
        p.granted = await _runtime(p.key);
      } else {
        p.granted = native[p.key] ?? false;
      }
    }
    if (mounted) setState(() {});
  }

  Future<void> _activate() async {
    setState(() => _busy = true);
    try {
      for (final p in _perms) {
        if (p.granted || (p.key == 'calls' && _callsAsked)) continue;
        if (p.key == 'bluetooth' || p.key == 'notifications') {
          p.granted = await _runtime(p.key, request: true);
          continue;
        }
        // Prominent disclosure before sensitive permissions (Google Play policy for Accessibility).
        final note = _disclosure[p.key];
        if (note != null) {
          if (!mounted) return;
          final ok = await confirm(context, p.label, note, ok: tr.permAgree);
          if (!ok) return;
        }
        // Opens system settings; the student returns here and taps again to continue.
        if (p.key == 'calls') _callsAsked = true;
        await LockBridge.instance.request(p.key);
        await _refresh();
        if (!p.granted) return;
      }
      await _refresh();
      if (!_allDone) return;
      await SessionStore.instance.setPermissionsDone();
      if (mounted) Navigator.of(context).pop();
    } finally {
      if (mounted) setState(() => _busy = false);
    }
  }

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      appBar: AppBar(title: const NzBrand()),
      body: SafeArea(
        child: Padding(
          padding: const EdgeInsets.all(24),
          child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
            Text(tr.fullLockTitle, style: const TextStyle(fontSize: 24, fontWeight: FontWeight.w700)),
            const SizedBox(height: 6),
            Text(tr.fullLockIntro,
                style: const TextStyle(color: Nz.muted, height: 1.5)),
            const SizedBox(height: 20),
            Expanded(
              child: ListView.separated(
                itemCount: _perms.length,
                separatorBuilder: (_, __) => const SizedBox(height: 8),
                itemBuilder: (_, i) {
                  final p = _perms[i];
                  return Container(
                    padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 12),
                    decoration: BoxDecoration(border: Border.all(color: Nz.border), borderRadius: BorderRadius.circular(8)),
                    child: Row(children: [
                      Icon(p.icon, color: Nz.ink, size: 22),
                      const SizedBox(width: 12),
                      Expanded(
                        child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
                          Text(p.label, style: const TextStyle(fontWeight: FontWeight.w600)),
                          Text(p.hint, style: const TextStyle(color: Nz.muted, fontSize: 12.5)),
                        ]),
                      ),
                      Icon(p.granted ? Icons.check_circle : Icons.radio_button_unchecked,
                          color: p.granted ? Nz.green : Nz.border,
                          semanticLabel: p.granted ? tr.permGranted : tr.permNotGranted),
                    ]),
                  );
                },
              ),
            ),
            PrimaryButton(_allDone ? tr.continueAction : tr.permEnable, busy: _busy, onPressed: _activate),
          ]),
        ),
      ),
    );
  }
}
