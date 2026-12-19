import 'dart:async';
import 'dart:io';

import 'package:flutter/material.dart';
import 'package:qr_flutter/qr_flutter.dart';

import '../../core/lock_bridge.dart';
import '../../core/qr_token.dart';
import '../../core/server_clock.dart';
import '../../core/session_store.dart';
import '../../core/student_controller.dart';
import '../../main.dart';
import '../shared/app_menu.dart';
import '../theme.dart';
import '../widgets.dart';
import 'locked_screen.dart';

/// الشاشة الرئيسية للطالب: رمز QR فقط.
class StudentHome extends StatefulWidget {
  const StudentHome({super.key});
  @override
  State<StudentHome> createState() => _StudentHomeState();
}

class _StudentHomeState extends State<StudentHome> with WidgetsBindingObserver {
  late final StudentController _c = StudentController(onSignedOut: signOutToLogin);
  late final QrToken _qr;
  Timer? _ui;
  bool _showManual = false;

  /// آيفون: لحد ما آبل توافق على «وضع الامتحان»، الحجز بيصير بـ«الوصول الموجّه».
  /// رمز الـ QR ما بيطلع إلا وهو شغّال، فالطالب ما بيوصل للمراقب وهو قادر يطلع من التطبيق.
  bool _guided = false;
  bool _checkingGuided = false;

  /// أول دخول بس: مربعات النظام العادية (سماح / عدم السماح) للبلوتوث والإشعارات، بدون أي شاشة إعدادات.
  Future<void> _askSystemPermissions() async {
    try {
      if (await SessionStore.instance.permissionsDone) return;
      await SessionStore.instance.setPermissionsDone();
      await LockBridge.instance.request('bluetooth');
      await LockBridge.instance.request('notifications');
      if (Platform.isAndroid) await LockBridge.instance.request('calls');
    } catch (_) {}
  }

  Future<void> _checkGuided() async {
    if (_checkingGuided) return;
    _checkingGuided = true;
    try {
      final on = await LockBridge.instance.guidedAccessOn();
      if (mounted && on != _guided) setState(() => _guided = on);
    } finally {
      _checkingGuided = false;
    }
  }

  @override
  void initState() {
    super.initState();
    final s = SessionStore.instance.current!;
    _qr = QrToken(s.deviceId, s.qrSecret);
    WidgetsBinding.instance.addObserver(this);
    _c.addListener(_onChange);
    _c.start();
    _askSystemPermissions();
    _checkGuided();
    _ui = Timer.periodic(const Duration(seconds: 1), (_) {
      _checkGuided();
      if (mounted) setState(() {});
    });
  }

  @override
  void dispose() {
    WidgetsBinding.instance.removeObserver(this);
    _ui?.cancel();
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
    if (mounted) setState(() {});
  }

  @override
  Widget build(BuildContext context) {
    if (_c.phase == StudentPhase.locked) {
      return LockedScreen(controller: _c);
    }
    final acc = SessionStore.instance.current!.account;
    final sess = _c.session;
    final checked = _c.phase == StudentPhase.checkedIn;
    // «الوصول الموجّه» صار اختياري: بدونه التطبيق بيشتغل بوضع المراقبة (أي خروج بينكشف عند المراقب).
    const requireGuided = false;
    final needGuided = requireGuided && !_guided && Theme.of(context).platform == TargetPlatform.iOS && _c.phase != StudentPhase.ended;
    if (needGuided) return _GuidedAccessGate(name: acc.fullName);

    final Widget status;
    if (checked && sess != null) {
      status = StatusPill('تم المسح${sess.seat != null ? ' · المقعد ${sess.seat}' : ''} — بانتظار بدء الامتحان',
          color: Nz.green, icon: Icons.check_circle_rounded);
    } else if (_c.phase == StudentPhase.ended) {
      // آيفون بوضع «الوصول الموجّه»: الطالب لازم يطلع منه بإيده بعد الامتحان
      status = _guided && Theme.of(context).platform == TargetPlatform.iOS
          ? const StatusPill('خلص الامتحان. للخروج: اكبس الزر الجانبي 3 مرات ثم «إنهاء»', color: Nz.green, icon: Icons.task_alt_rounded)
          : const StatusPill('خلص الامتحان، بالتوفيق', color: Nz.muted, icon: Icons.task_alt_rounded);
    } else if (!_c.online) {
      status = const StatusPill('بلا إنترنت — المراقبة شغالة بالبلوتوث', color: Nz.amber, icon: Icons.wifi_off_rounded);
    } else if (!ServerClock.synced) {
      status = const StatusPill('جارٍ مزامنة الوقت…', color: Nz.muted, icon: Icons.schedule_rounded);
    } else {
      status = const StatusPill('اعرض الرمز للمراقب عند باب القاعة', color: Nz.navy, icon: Icons.qr_code_2_rounded);
    }

    return Scaffold(
      appBar: AppBar(title: const NzBrand(), automaticallyImplyLeading: false, actions: [
        Builder(builder: (c) => IconButton(icon: const Icon(Icons.menu_rounded), onPressed: () => Scaffold.of(c).openEndDrawer())),
        const SizedBox(width: 4),
      ]),
      endDrawer: const AppMenu(),
      body: SafeArea(
        child: RefreshIndicator(
          onRefresh: _c.refreshNow,
          child: ListView(padding: const EdgeInsets.fromLTRB(24, 24, 24, 24), children: [
            FadeSlideIn(
              child: Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
                  Text(acc.fullName, style: Nz.heading(30)),
                  const SizedBox(height: 6),
                  Text(acc.number ?? '', textDirection: TextDirection.ltr, textAlign: TextAlign.right, style: Nz.display(26, color: Nz.muted)),
                  const SizedBox(height: 20),
                  const Divider(),
                  const SizedBox(height: 28),
                  // ظهور الرمز: بيكبر شوي وبيوضح مرة وحدة أول ما تفتح الشاشة
                  Center(child: TweenAnimationBuilder<double>(
                    tween: Tween(begin: 0, end: 1),
                    duration: const Duration(milliseconds: 520),
                    curve: Curves.easeOutQuart,
                    builder: (_, t, child) => Opacity(opacity: t, child: Transform.scale(scale: 0.94 + 0.06 * t, child: child)),
                    child: GestureDetector(
                    onLongPress: () => setState(() => _showManual = !_showManual),
                    child: AnimatedSwitcher(
                      duration: const Duration(milliseconds: 250),
                      child: QrImageView(
                        key: ValueKey(_qr.qrPayload()),
                        data: _qr.qrPayload(),
                        size: 280,
                        gapless: true,
                        padding: EdgeInsets.zero,
                        errorCorrectionLevel: QrErrorCorrectLevel.M,
                        eyeStyle: const QrEyeStyle(eyeShape: QrEyeShape.square, color: Nz.ink),
                        dataModuleStyle: const QrDataModuleStyle(dataModuleShape: QrDataModuleShape.square, color: Nz.ink),
                      ),
                    ),
                  ),
                  )),
                  const SizedBox(height: 24),
                  Row(mainAxisAlignment: MainAxisAlignment.center, children: [
                    SizedBox(
                      width: 16, height: 16,
                      child: CircularProgressIndicator(
                        value: _qr.secondsLeft / QrToken.stepSeconds, strokeWidth: 2,
                        color: Nz.ink, backgroundColor: Nz.border),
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
                              const SizedBox(height: 4),
                              Text(_qr.manualCode(), textDirection: TextDirection.ltr, style: Nz.display(44).copyWith(letterSpacing: 6)),
                            ]),
                          )
                        : const SizedBox(width: double.infinity),
                  ),
                ]),
            ),
            const SizedBox(height: 24),
            const Divider(),
            const SizedBox(height: 18),
            FadeSlideIn(delayMs: 80, child: Center(child: AnimatedSwitcher(duration: const Duration(milliseconds: 250), child: status))),
            const SizedBox(height: 14),
            const Text('اضغط مطوّلاً على الرمز لإظهار الرمز اليدوي', textAlign: TextAlign.center,
                style: TextStyle(color: Nz.gray, fontSize: 12.5)),
          ]),
        ),
      ),
    );
  }
}

/// قبل ما يطلع رمز الـ QR على الآيفون: الطالب لازم يشغّل «الوصول الموجّه»
/// (بيحجز الجوال جوّا نزاهة). الشاشة بتتحول للرمز لحالها أول ما ينشغّل.
class _GuidedAccessGate extends StatelessWidget {
  final String name;
  const _GuidedAccessGate({required this.name});

  @override
  Widget build(BuildContext context) {
    Widget step(String n, String title, String body) => Padding(
          padding: const EdgeInsets.only(bottom: 14),
          child: Row(crossAxisAlignment: CrossAxisAlignment.start, children: [
            Container(
              width: 28, height: 28, alignment: Alignment.center,
              decoration: BoxDecoration(border: Border.all(color: Nz.ink), shape: BoxShape.circle),
              child: Text(n, style: Nz.display(15)),
            ),
            const SizedBox(width: 12),
            Expanded(
              child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
                Text(title, style: const TextStyle(fontSize: 16, fontWeight: FontWeight.w500)),
                const SizedBox(height: 3),
                Text(body, style: const TextStyle(color: Nz.muted, height: 1.45)),
              ]),
            ),
          ]),
        );
    return Scaffold(
      appBar: AppBar(title: const NzBrand(), automaticallyImplyLeading: false, actions: [
        Builder(builder: (c) => IconButton(icon: const Icon(Icons.menu_rounded), onPressed: () => Scaffold.of(c).openEndDrawer())),
        const SizedBox(width: 4),
      ]),
      endDrawer: const AppMenu(),
      body: SafeArea(
        child: ListView(padding: const EdgeInsets.fromLTRB(20, 8, 20, 24), children: [
          NzCard(
              padding: const EdgeInsets.fromLTRB(20, 22, 20, 10),
              borderColor: Nz.amber,
              child: Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
                const Icon(Icons.lock_outline_rounded, color: Nz.amber, size: 40),
                const SizedBox(height: 10),
                Text('قفل الجوال قبل الامتحان', textAlign: TextAlign.center, style: Nz.heading(24)),
                const SizedBox(height: 6),
                const Text('رمز الدخول بيطلع بعد ما تشغّل «الوصول الموجّه». هيك بيضل جوالك جوّا نزاهة حتى نهاية الامتحان.',
                    textAlign: TextAlign.center, style: TextStyle(color: Nz.muted, height: 1.5)),
                const SizedBox(height: 22),
                step('1', 'شغّل الميزة (مرة وحدة بس)', 'الإعدادات ← تسهيلات الاستخدام ← الوصول الموجّه ← شغّله'),
                step('2', 'ارجع لهون', 'افتح نزاهة على هاي الشاشة'),
                step('3', 'اكبس الزر الجانبي 3 مرات', 'وبعدين اكبس «ابدأ» فوق على اليمين'),
              ]),
          ),
          const SizedBox(height: 18),
          Center(child: StatusPill('بانتظار تشغيل الوصول الموجّه…', color: Nz.amber, icon: Icons.hourglass_top_rounded)),
          const SizedBox(height: 12),
          Text(name, textAlign: TextAlign.center, style: const TextStyle(color: Nz.gray, fontSize: 12.5)),
        ]),
      ),
    );
  }
}

