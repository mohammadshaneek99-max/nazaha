import 'dart:io';

import 'package:flutter/material.dart';
import 'package:permission_handler/permission_handler.dart';

import '../../core/lock_bridge.dart';
import '../../core/session_store.dart';
import '../student/student_home.dart';
import '../theme.dart';
import '../widgets.dart';

/// شاشة الأذونات (مرة واحدة). زر واحد «تفعيل» يمر على الأذونات الناقصة واحداً تلو الآخر.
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
  late final List<_Perm> _perms = Platform.isIOS
      ? [
          _Perm('screen_time', 'قفل التطبيقات', 'Screen Time لحجز الجهاز أثناء الامتحان', Icons.lock_outline),
          _Perm('bluetooth', 'البلوتوث', 'للتواصل مع جهاز المراقب بدون إنترنت', Icons.bluetooth),
          _Perm('notifications', 'الإشعارات', 'لتنبيهك بموعد الامتحان', Icons.notifications_none),
        ]
      : [
          _Perm('accessibility', 'قفل التطبيقات', 'تفعيل «نزاهة» في إمكانية الوصول', Icons.lock_outline),
          _Perm('overlay', 'العرض فوق التطبيقات', 'لإعادة شاشة الامتحان فوراً', Icons.layers_outlined),
          _Perm('dnd', 'عدم الإزعاج', 'لإيقاف المكالمات والرسائل أثناء الامتحان', Icons.do_not_disturb_on_outlined),
          _Perm('calls', 'رفض المكالمات', 'يرفض أي مكالمة جاية أثناء الامتحان فقط', Icons.phone_disabled_outlined),
          _Perm('vpn', 'قطع الإنترنت', 'يقطع الإنترنت عن باقي التطبيقات أثناء الامتحان', Icons.wifi_off_outlined),
          _Perm('device_admin', 'منع الحذف', 'يمنع حذف التطبيق أثناء الامتحان', Icons.admin_panel_settings_outlined),
          _Perm('battery', 'العمل بالخلفية', 'حتى لا يوقف النظام المراقبة', Icons.battery_charging_full_outlined),
          _Perm('bluetooth', 'البلوتوث', 'للتواصل مع جهاز المراقب بدون إنترنت', Icons.bluetooth),
          _Perm('notifications', 'الإشعارات', 'مطلوبة لتشغيل المراقبة في الخلفية', Icons.notifications_none),
        ];

  bool _busy = false;

  static const _disclosure = {
    'accessibility':
        'نزاهة بتستخدم خدمة «إمكانية الوصول» عشان تعرف بس إذا طلعت من التطبيق لتطبيق ثاني وقت الامتحان، فبترجّعك لنزاهة وبتبلّغ المراقب.\n\n'
        'ما بتقرأ محتوى شاشتك ولا رسائلك ولا صورك، وما بتجمع أي بيانات شخصية، وما بتشتغل إلا بين بداية الامتحان ونهايته.',
    'vpn':
        'نزاهة بتشغّل «VPN» محلي على جوالك وقت الامتحان بس، وظيفته يقطع الإنترنت عن باقي التطبيقات.\n\n'
        'ما في سيرفر VPN، وما بيمرّ أي إنترنت من خلالنا، وما بنشوف أي إشي من تصفحك. بيوقف لحاله أول ما يخلص الامتحان.',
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
    List<Permission> list;
    if (key == 'bluetooth') {
      list = Platform.isIOS
          ? [Permission.bluetooth]
          : [Permission.bluetoothAdvertise, Permission.bluetoothScan, Permission.bluetoothConnect];
    } else {
      list = [Permission.notification];
    }
    if (request) await list.request();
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
        if (p.granted) continue;
        if (p.key == 'bluetooth' || p.key == 'notifications') {
          p.granted = await _runtime(p.key, request: true);
          continue;
        }
        // إفصاح واضح وموافقة قبل الأذونات الحساسة (شرط Google Play لإمكانية الوصول والـ VPN)
        final note = _disclosure[p.key];
        if (note != null) {
          if (!mounted) return;
          final ok = await confirm(context, p.label, note, ok: 'موافق، كمّل');
          if (!ok) {
            if (mounted) setState(() {});
            return;
          }
        }
        // يفتح صفحة الإعداد؛ نعود لهذه الشاشة بعدها ونكمل بالضغط مرة أخرى
        try {
          await LockBridge.instance.request(p.key);
        } catch (_) {}
        await _refresh();
        // Screen Time ينتظر موافقة Apple: ما نوقف الطالب عنده.
        // Screen Time ورفض المكالمات اختياريين: ما نوقف الطالب عندهم
        if (!p.granted && p.key != 'screen_time' && p.key != 'calls') {
          if (mounted) setState(() {});
          return;
        }
      }
      await _refresh();
      if (_perms.every((p) => p.granted || p.key == 'screen_time' || p.key == 'calls')) {
        await SessionStore.instance.setPermissionsDone();
        if (!mounted) return;
        if (Navigator.of(context).canPop()) {
          Navigator.of(context).pop(); // انفتحت من القائمة: بنرجع للشاشة الرئيسية
        } else {
          Navigator.of(context).pushReplacement(MaterialPageRoute(builder: (_) => const StudentHome()));
        }
      }
    } finally {
      if (mounted) setState(() => _busy = false);
    }
  }

  @override
  Widget build(BuildContext context) {
    final allDone = _perms.every((p) => p.granted || p.key == 'screen_time' || p.key == 'calls');
    return Scaffold(
      appBar: AppBar(title: const NzBrand()),
      body: SafeArea(
        child: Padding(
          padding: const EdgeInsets.all(24),
          child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
            const Text('خطوة أخيرة', style: TextStyle(fontSize: 24, fontWeight: FontWeight.w300)),
            const SizedBox(height: 6),
            const Text('نحتاج بعض الأذونات لتفعيل وضع الامتحان.', style: TextStyle(color: Nz.muted)),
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
                          Text(p.label, style: const TextStyle(fontWeight: FontWeight.w500)),
                          Text(p.hint, style: const TextStyle(color: Nz.muted, fontSize: 12.5)),
                        ]),
                      ),
                      Icon(p.granted ? Icons.check_circle : Icons.radio_button_unchecked,
                          color: p.granted ? Nz.green : Nz.border),
                    ]),
                  );
                },
              ),
            ),
            PrimaryButton(allDone ? 'متابعة' : 'تفعيل', busy: _busy, onPressed: _activate),
          ]),
        ),
      ),
    );
  }
}
