import 'dart:async';
import 'package:flutter/foundation.dart';
import 'package:flutter/material.dart';
import 'package:permission_handler/permission_handler.dart';
import 'package:qr_flutter/qr_flutter.dart';

import '../../core/app_flow.dart';
import '../../core/ble.dart';
import '../../core/client_log.dart';
import '../../core/lock_bridge.dart';
import '../../core/qr_token.dart';
import '../../core/server_clock.dart';
import '../../core/session_store.dart';
import '../../core/student_controller.dart';
import '../shared/app_menu.dart';
import '../shared/visibility_screen.dart';
import '../theme.dart';
import '../widgets.dart';
import 'locked_screen.dart';
import 'student_permissions.dart';
import 'student_words.dart';

class StudentHome extends StatefulWidget {
  /// Tests hand in a controller that already holds an exam; the app lets the screen make its own.
  final StudentController? controller;
  const StudentHome({super.key, this.controller});
  @override
  State<StudentHome> createState() => _StudentHomeState();
}

class _StudentHomeState extends State<StudentHome> with WidgetsBindingObserver {
  late final StudentController _c = widget.controller ?? StudentController(onSignedOut: signOutToLogin);
  late final QrToken _qr;

  /// Kept here because the store is emptied while this screen is still on its way out.
  late final Account _account;
  Timer? _ui;
  bool _showManual = false;

  /// iOS Guided Access; only the student can end it.
  bool _guided = false;

  /// Without a passcode iOS cannot tell a dark screen from leaving the app, and an honest student
  /// would be reported, so no code is shown until one is set.
  bool _passcode = true;
  bool _checkingDevice = false;
  bool _wasLocked = false;
  bool _bluetoothOff = false;
  StreamSubscription<bool>? _radio;
  bool _promptsDone = false;
  List<StudentPermission> _missing = const [];

  /// Plain system prompts after the first-run explanation, long before any exam.
  Future<void> _askSystemPermissions() async {
    try {
      final firstRun = !await SessionStore.instance.permissionsDone;
      // Say what is seen before the system asks for anything.
      if (firstRun && mounted) {
        await Navigator.of(context).push(MaterialPageRoute(builder: (_) => const VisibilityScreen(firstRun: true)));
      }
      if (firstRun) await SessionStore.instance.setPermissionsDone();
      await StudentPermission.ask(firstRun: firstRun);
    } catch (e) {
      // The scan must not wait for a prompt; the notice under the code names a permission that is still missing.
      ClientLog.once('student_first_run_prompt', e);
    }
  }

  /// Not before the prompts: until then every permission reads as refused.
  Future<void> _checkPermissions() async {
    if (!_promptsDone) return;
    try {
      final missing = await StudentPermission.missing();
      if (mounted && !listEquals(missing, _missing)) setState(() => _missing = missing);
    } catch (e) {
      ClientLog.once('student_permission_check', e);
    }
  }

  Future<void> _checkDevice() async {
    if (_checkingDevice) return;
    _checkingDevice = true;
    try {
      final on = await LockBridge.instance.guidedAccessOn();
      final pass = await LockBridge.instance.hasPasscode();
      if (mounted && (on != _guided || pass != _passcode)) {
        setState(() {
          _guided = on;
          _passcode = pass;
        });
      }
    } finally {
      _checkingDevice = false;
    }
  }

  @override
  void initState() {
    super.initState();
    final s = SessionStore.instance.current!;
    _account = s.account;
    _qr = QrToken(s.deviceId, s.qrSecret);
    WidgetsBinding.instance.addObserver(this);
    _c.addListener(_onChange);
    _c.start();
    // Only after the first-run prompts: touching Bluetooth earlier would ask for it before the explanation.
    _askSystemPermissions().whenComplete(() {
      if (!mounted) return;
      _promptsDone = true;
      _checkPermissions();
      _radio = BleService.instance.radioOff.listen((off) {
        if (mounted) setState(() => _bluetoothOff = off);
      }, onError: (_) {});
    });
    _checkDevice();
    _ui = Timer.periodic(const Duration(seconds: 1), (_) {
      _checkDevice();
      if (mounted) setState(() {});
    });
  }

  @override
  void dispose() {
    WidgetsBinding.instance.removeObserver(this);
    _ui?.cancel();
    _radio?.cancel();
    _c.removeListener(_onChange);
    _c.dispose();
    super.dispose();
  }

  @override
  void didChangeAppLifecycleState(AppLifecycleState state) {
    if (state == AppLifecycleState.resumed) {
      _c.start();
      // Back from the settings app, where a permission may have been granted.
      _checkPermissions();
    } else if (state == AppLifecycleState.paused) {
      _c.pauseLight();
    }
  }

  void _onChange() {
    if (!mounted) return;
    final locked = _c.phase == StudentPhase.locked;
    // The lock can arrive while the student is on another page, such as their record.
    if (locked && !_wasLocked) Navigator.of(context).popUntil((r) => r.isFirst);
    _wasLocked = locked;
    setState(() {});
  }

  @override
  Widget build(BuildContext context) {
    if (_c.phase == StudentPhase.locked) {
      return LockedScreen(controller: _c);
    }
    final sess = _c.session;
    final checked = _c.phase == StudentPhase.checkedIn;
    final released = _c.phase == StudentPhase.ended && sess?.released == true;

    Widget status;
    if (checked && sess != null) {
      status = StatusPill('تم المسح${sess.seat != null ? ' · المقعد ${sess.seat}' : ''} · بانتظار بدء الامتحان',
          color: StudentInk.green, icon: Icons.check_circle_rounded);
    } else if (released) {
      status = const StatusPill('أخرجك المراقب من الامتحان. يمكنك استخدام جوالك الآن',
          color: StudentInk.green, icon: Icons.task_alt_rounded);
    } else if (_c.phase == StudentPhase.ended) {
      status = _guided && Theme.of(context).platform == TargetPlatform.iOS
          ? const StatusPill('انتهى الامتحان. اضغط الزر الجانبي 3 مرات ثم «إنهاء»', color: StudentInk.green, icon: Icons.task_alt_rounded)
          : const StatusPill('انتهى الامتحان. يمكنك استخدام جوالك الآن', color: StudentInk.green, icon: Icons.task_alt_rounded);
    } else if (!_passcode) {
      status = const SizedBox.shrink();
    } else if (!_c.online) {
      // The code is read without internet, but the phone only learns of the scan once it is back.
      status = const StatusPill('لا يوجد إنترنت. الرمز يعمل، لكن شغّل الإنترنت قبل بدء الامتحان',
          color: StudentInk.amber, icon: Icons.wifi_off_rounded);
    } else if (!ServerClock.synced) {
      status = const StatusPill('لحظة، نضبط الوقت…', color: Nz.navy, icon: Icons.schedule_rounded);
    } else {
      status = const StatusPill('حط جوالك صامت، واعرض الرمز للمراقب عند الباب', color: Nz.navy, icon: Icons.qr_code_2_rounded);
    }
    if (_c.battery <= 15 && _passcode && !checked && _c.phase != StudentPhase.ended) {
      status = StatusPill('بطاريتك ${_c.battery}%. اشحن جوالك قبل الامتحان', color: Nz.amber, icon: Icons.battery_alert_rounded);
    }
    if (_bluetoothOff && _passcode && !checked && _c.phase != StudentPhase.ended) {
      status = const StatusPill('البلوتوث مطفأ. شغّله قبل دخول القاعة', color: StudentInk.amber, icon: Icons.bluetooth_disabled_rounded);
    }

    return Scaffold(
      appBar: AppBar(title: const NzBrand(), automaticallyImplyLeading: false, actions: [
        Builder(
          builder: (c) => IconButton(
            tooltip: 'القائمة',
            icon: const Icon(Icons.menu_rounded),
            onPressed: () => Scaffold.of(c).openEndDrawer(),
          ),
        ),
        const SizedBox(width: 4),
      ]),
      endDrawer: const AppMenu(),
      body: SafeArea(
        child: RefreshIndicator(
          onRefresh: _c.refreshNow,
          child: ListView(padding: const EdgeInsets.fromLTRB(20, 8, 20, 24), children: [
            FadeSlideIn(
              child: NzCard(
                padding: const EdgeInsets.fromLTRB(20, 22, 20, 20),
                borderColor: checked || released ? Nz.green : null,
                child: Column(children: [
                  Text(_account.fullName, textAlign: TextAlign.center, style: const TextStyle(fontSize: 21, fontWeight: FontWeight.w800)),
                  const SizedBox(height: 2),
                  Text(_account.number ?? '', textAlign: TextAlign.center,
                      style: const TextStyle(fontSize: 15, color: Nz.muted, letterSpacing: 1.5, fontWeight: FontWeight.w500)),
                  const SizedBox(height: 18),
                  if (_passcode) ..._code() else const _PasscodeNeeded(),
                ]),
              ),
            ),
            const SizedBox(height: 18),
            FadeSlideIn(
              delayMs: 80,
              // A scan or the end of the exam changes this line while a screen reader is elsewhere.
              child: Semantics(
                liveRegion: true,
                child: Center(child: AnimatedSwitcher(duration: const Duration(milliseconds: 250), child: status)),
              ),
            ),
            if (_passcode && !checked)
              for (final p in _missing) ...[
                const SizedBox(height: 10),
                _PermissionNotice(p),
              ],
            if (_passcode) ...[
              const SizedBox(height: 6),
              Center(
                child: TextButton(
                  onPressed: () => setState(() => _showManual = !_showManual),
                  child: Text(_showManual ? 'إخفاء الرمز اليدوي' : 'الكاميرا لم تقرأ الرمز؟ أظهر الرمز اليدوي'),
                ),
              ),
            ],
          ]),
        ),
      ),
    );
  }

  List<Widget> _code() => [
        GestureDetector(
          onLongPress: () => setState(() => _showManual = !_showManual),
          child: AnimatedSwitcher(
            duration: const Duration(milliseconds: 250),
            child: QrImageView(
              key: ValueKey(_qr.qrPayload()),
              data: _qr.qrPayload(),
              size: 236,
              gapless: true,
              padding: EdgeInsets.zero,
              semanticsLabel: 'رمز الدخول. اعرضه للمراقب عند باب القاعة',
              errorCorrectionLevel: QrErrorCorrectLevel.M,
              eyeStyle: const QrEyeStyle(eyeShape: QrEyeShape.square, color: Nz.navy),
              dataModuleStyle: const QrDataModuleStyle(dataModuleShape: QrDataModuleShape.square, color: Nz.navy),
            ),
          ),
        ),
        const SizedBox(height: 18),
        Row(mainAxisAlignment: MainAxisAlignment.center, children: [
          SizedBox(
            width: 16,
            height: 16,
            child: CircularProgressIndicator(
              semanticsLabel: 'الوقت حتى تجدّد الرمز',
              value: _qr.secondsLeft / QrToken.stepSeconds,
              strokeWidth: 2.4,
              color: Nz.green,
              backgroundColor: Nz.border,
              strokeCap: StrokeCap.round,
            ),
          ),
          const SizedBox(width: 8),
          const Text('الرمز يتجدّد تلقائياً', style: TextStyle(color: Nz.muted, fontSize: 13)),
        ]),
        AnimatedSize(
          duration: const Duration(milliseconds: 220),
          curve: Curves.easeOut,
          child: _showManual
              ? Padding(
                  padding: const EdgeInsets.only(top: 18),
                  child: Column(children: [
                    const Text('أعطِ المراقب هذا الرمز مع رقمك الجامعي', style: TextStyle(color: Nz.muted, fontSize: 13)),
                    Semantics(
                      // Read digit by digit, not as one number in the hundreds of thousands.
                      label: _qr.manualCode().split('').join(' '),
                      excludeSemantics: true,
                      child: Text(_qr.manualCode(),
                          textDirection: TextDirection.ltr,
                          style: const TextStyle(fontSize: 32, fontWeight: FontWeight.w800, letterSpacing: 8, color: Nz.navy)),
                    ),
                  ]),
                )
              : const SizedBox(width: double.infinity),
        ),
      ];
}

class _PasscodeNeeded extends StatelessWidget {
  const _PasscodeNeeded();

  @override
  Widget build(BuildContext context) => ConstrainedBox(
        // As tall as the code it stands in for; taller when the system text size needs it.
        constraints: const BoxConstraints(minHeight: 236),
        child: const Column(mainAxisAlignment: MainAxisAlignment.center, children: [
          Icon(Icons.lock_open_rounded, size: 52, color: Nz.amber),
          SizedBox(height: 14),
          Text('ضع رمز قفل لجوالك أولاً', textAlign: TextAlign.center, style: TextStyle(fontSize: 18, fontWeight: FontWeight.w700)),
          SizedBox(height: 8),
          Text(
            'بدونه لا يعرف نزاهة أنك أطفأت الشاشة، وقد يظهر عليك تنبيه بالخطأ.\n'
            'من الإعدادات: Face ID & Passcode ثم Turn Passcode On، وارجع إلى نزاهة.\n'
            'إن لم تستطع الآن فاطلب من المراقب أن يسجّلك بلا جوال.',
            textAlign: TextAlign.center,
            style: TextStyle(color: Nz.muted, fontSize: 13.5, height: 1.6),
          ),
        ]),
      );
}

/// A permission the student refused, with the one tap that fixes it.
class _PermissionNotice extends StatelessWidget {
  final StudentPermission permission;
  const _PermissionNotice(this.permission);

  @override
  Widget build(BuildContext context) => Semantics(
        button: true,
        child: Material(
          color: Nz.amberSoft,
          borderRadius: BorderRadius.circular(14),
          child: InkWell(
            borderRadius: BorderRadius.circular(14),
            onTap: openAppSettings,
            child: Padding(
              padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 12),
              child: Row(children: [
                Icon(
                  permission == StudentPermission.bluetooth ? Icons.bluetooth_disabled_rounded : Icons.notifications_off_outlined,
                  color: Nz.amber,
                ),
                const SizedBox(width: 12),
                Expanded(
                  child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
                    Text(permission.problem, style: const TextStyle(fontWeight: FontWeight.w700, fontSize: 14)),
                    Text('${permission.why}. اضغط هنا لفتح الإعدادات', style: const TextStyle(color: Nz.muted, fontSize: 13, height: 1.5)),
                  ]),
                ),
              ]),
            ),
          ),
        ),
      );
}
