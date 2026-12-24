import 'package:flutter/material.dart';

import '../theme.dart';
import '../widgets.dart';

/// Shown to a student before the first permission prompt, and from the menu afterwards.
class VisibilityScreen extends StatelessWidget {
  /// On first run the only way on is the button.
  final bool firstRun;
  const VisibilityScreen({super.key, this.firstRun = false});

  static const _seen = [
    'إذا طلعت من نزاهة أو رجعت عليه',
    'إذا انفتح قفل الشاشة، وإذا الشاشة شغّالة أو مطفية',
    'نسبة البطارية',
    'إذا الجوال تحرّك عن مكانه',
    'إنه في مكالمة شغّالة، بدون رقم ولا اسم',
    'إنه الكاميرا اشتغلت، بدون أي صورة',
    'إشارة البلوتوث من الأجهزة القريبة منك، زي سماعة أو ساعة',
    'إذا انقطع الاتصال أو انطفى الجوال',
  ];

  static const _unseen = [
    'صورك ورسائلك ومحادثاتك',
    'اللي على شاشتك',
    'صوتك أو أي تسجيل من الكاميرا والمايك',
    'مع مين بتحكي',
    'موقعك',
  ];

  @override
  Widget build(BuildContext context) {
    return PopScope(
      canPop: !firstRun,
      child: Scaffold(
        appBar: AppBar(title: const Text('شو بينشاف وشو لا'), automaticallyImplyLeading: !firstRun),
        body: SafeArea(
          child: ListView(padding: const EdgeInsets.fromLTRB(20, 8, 20, 24), children: [
            const Text('من مسح رمزك عند باب القاعة لحد نهاية الامتحان، وبس.', style: TextStyle(color: Nz.muted)),
            const SizedBox(height: 16),
            const _Group(title: 'المراقب بيشوف', icon: Icons.visibility_outlined, color: Nz.navy, lines: _seen),
            const SizedBox(height: 14),
            const _Group(title: 'ما حدا بيشوف', icon: Icons.visibility_off_outlined, color: Nz.green, lines: _unseen),
            const SizedBox(height: 16),
            const Text('التنبيه مش مخالفة. المراقب هو اللي بيقرر، وإلك حق الاعتراض من سجل امتحاناتك.',
                style: TextStyle(color: Nz.muted)),
            if (firstRun) ...[
              const SizedBox(height: 16),
              // Asked now, long before any exam, so no system question covers the app at the hall door.
              const Text('بعد هذه الصفحة يسألك جوالك عن الإشعارات والبلوتوث. اسمح بهما: الإشعارات تخبرك أن الامتحان انتهى، '
                  'والبلوتوث يُظهر جوالك للمراقب داخل القاعة.'),
              const SizedBox(height: 24),
              PrimaryButton('متابعة', onPressed: () => Navigator.of(context).pop()),
            ],
          ]),
        ),
      ),
    );
  }
}

class _Group extends StatelessWidget {
  final String title;
  final IconData icon;
  final Color color;
  final List<String> lines;
  const _Group({required this.title, required this.icon, required this.color, required this.lines});

  @override
  Widget build(BuildContext context) {
    return NzCard(
      child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
        Row(children: [
          Icon(icon, color: color),
          const SizedBox(width: 10),
          Text(title, style: TextStyle(fontWeight: FontWeight.w700, fontSize: 16, color: color)),
        ]),
        const SizedBox(height: 10),
        for (final line in lines)
          Padding(
            padding: const EdgeInsets.symmetric(vertical: 4),
            child: Row(crossAxisAlignment: CrossAxisAlignment.start, children: [
              Padding(
                padding: const EdgeInsets.only(top: 8),
                child: Icon(Icons.circle, size: 6, color: color),
              ),
              const SizedBox(width: 10),
              Expanded(child: Text(line)),
            ]),
          ),
      ]),
    );
  }
}
