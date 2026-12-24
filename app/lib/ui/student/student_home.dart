import 'dart:async';
import 'package:flutter/material.dart';
import 'package:qr_flutter/qr_flutter.dart';

import '../../core/ble.dart';
import '../../core/lock_bridge.dart';
import '../../core/qr_token.dart';
import '../../core/server_clock.dart';
import '../../core/session_store.dart';
import '../../core/student_controller.dart';
import '../../main.dart';
import '../shared/app_menu.dart';
import '../shared/visibility_screen.dart';
import '../theme.dart';
import '../widgets.dart';
import 'locked_screen.dart';

class StudentHome extends StatefulWidget {
  const StudentHome({super.key});
  @override
  State<StudentHome> createState() => _StudentHomeState();
}

class _StudentHomeState extends State<StudentHome> with WidgetsBindingObserver {
  late final StudentController _c = StudentController(onSignedOut: signOutToLogin);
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

  /// First launch only: plain system prompts, no custom permissions screen.
  Future<void> _askSystemPermissions() async {
    try {
      if (await SessionStore.instance.permissionsDone) return;
      // Say what is seen before the system asks for anything.
      if (mounted) {
        await Navigator.of(context).push(MaterialPageRoute(builder: (_) => const VisibilityScreen(firstRun: true)));
      }
      await SessionStore.instance.setPermissionsDone();
      await LockBridge.instance.request('bluetooth');
      await LockBridge.instance.request('notifications');
    } catch (_) {}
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

    Widget status;
    if (checked && sess != null) {
      status = StatusPill('تم المسح${sess.seat != null ? ' · المقعد ${sess.seat}' : ''} — بانتظار بدء الامتحان',
          color: Nz.green, icon: Icons.check_circle_rounded);
    } else if (_c.phase == StudentPhase.ended) {
      status = _guided && Theme.of(context).platform == TargetPlatform.iOS
          ? const StatusPill('خلص الامتحان. للخروج: اكبس الزر الجانبي 3 مرات ثم «إنهاء»', color: Nz.green, icon: Icons.task_alt_rounded)
          : const StatusPill('خلص الامتحان، بالتوفيق', color: Nz.muted, icon: Icons.task_alt_rounded);
    } else if (!_passcode) {
      status = const SizedBox.shrink();
    } else if (!_c.online) {
      status = const StatusPill('بلا إنترنت، والرمز بيشتغل عادي', color: Nz.amber, icon: Icons.wifi_off_rounded);
    } else if (!ServerClock.synced) {
      status = const StatusPill('جارٍ مزامنة الوقت…', color: Nz.muted, icon: Icons.schedule_rounded);
    } else {
      status = const StatusPill('حط جوالك صامت، واعرض الرمز للمراقب عند الباب', color: Nz.navy, icon: Icons.qr_code_2_rounded);
    }
    if (_c.battery <= 15 && _passcode && !checked && _c.phase != StudentPhase.ended) {
      status = StatusPill('بطاريتك ${_c.battery}%. اشحن جوالك قبل الامتحان', color: Nz.amber, icon: Icons.battery_alert_rounded);
    }
    if (_bluetoothOff && _passcode && !checked && _c.phase != StudentPhase.ended) {
      status = const StatusPill('البلوتوث مطفي. شغّله قبل ما تدخل القاعة', color: Nz.amber, icon: Icons.bluetooth_disabled_rounded);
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
                borderColor: checked ? Nz.green : null,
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
            FadeSlideIn(delayMs: 80, child: Center(child: AnimatedSwitcher(duration: const Duration(milliseconds: 250), child: status))),
            if (_passcode) ...const [
              SizedBox(height: 14),
              Text('اضغط مطوّلاً على الرمز لإظهار الرمز اليدوي',
                  textAlign: TextAlign.center, style: TextStyle(color: Nz.muted, fontSize: 12.5)),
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
              semanticsLabel: 'رمز QR للمراقب',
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
              value: _qr.secondsLeft / QrToken.stepSeconds,
              strokeWidth: 2.4,
              color: Nz.green,
              backgroundColor: Nz.border,
              strokeCap: StrokeCap.round,
            ),
          ),
          const SizedBox(width: 8),
          const Text('الرمز بيتجدد تلقائياً', style: TextStyle(color: Nz.muted, fontSize: 13)),
        ]),
        AnimatedSize(
          duration: const Duration(milliseconds: 220),
          curve: Curves.easeOut,
          child: _showManual
              ? Padding(
                  padding: const EdgeInsets.only(top: 18),
                  child: Column(children: [
                    const Text('الرمز اليدوي', style: TextStyle(color: Nz.muted, fontSize: 13)),
                    Text(_qr.manualCode(),
                        style: const TextStyle(fontSize: 32, fontWeight: FontWeight.w800, letterSpacing: 8, color: Nz.navy)),
                  ]),
                )
              : const SizedBox(width: double.infinity),
        ),
      ];
}

class _PasscodeNeeded extends StatelessWidget {
  const _PasscodeNeeded();

  @override
  Widget build(BuildContext context) => const SizedBox(
        height: 236,
        child: Column(mainAxisAlignment: MainAxisAlignment.center, children: [
          Icon(Icons.lock_open_rounded, size: 52, color: Nz.amber),
          SizedBox(height: 14),
          Text('حط رمز قفل لجوالك أول', style: TextStyle(fontSize: 18, fontWeight: FontWeight.w700)),
          SizedBox(height: 8),
          Text(
            'بدونه نزاهة ما بيعرف إنك طفيت الشاشة، وممكن يطلع عليك تنبيه بالغلط.\nمن الإعدادات: Face ID & Passcode',
            textAlign: TextAlign.center,
            style: TextStyle(color: Nz.muted, fontSize: 13.5, height: 1.6),
          ),
        ]),
      );
}
