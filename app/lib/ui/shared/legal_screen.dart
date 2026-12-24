import 'package:flutter/material.dart';

import '../../config.dart';
import '../../l10n/l10n.dart';
import '../theme.dart';

enum LegalKind { privacy, terms, help }

/// The privacy text is a short form of docs/privacy.html, the published policy; keep the two in step.
class LegalScreen extends StatelessWidget {
  final LegalKind kind;
  const LegalScreen({super.key, required this.kind});

  static List<(String, String)> get _privacy => [
    (tr.legalCollectTitle, tr.legalCollectBody),
    (tr.legalNotCollectTitle, tr.legalNotCollectBody),
    (tr.legalSignalsTitle, tr.legalSignalsBody),
    (tr.legalMedicalTitle, tr.legalMedicalBody),
    (tr.legalWhenTitle, tr.legalWhenBody),
    if (AppConfig.fullLock)
      (tr.fullLockTitle, tr.legalFullLockBody),
    (tr.legalWhoTitle, tr.legalWhoBody),
    (tr.legalRetentionTitle, tr.legalRetentionBody),
    (tr.legalContactTitle, tr.legalContactBody),
  ];

  static List<(String, String)> get _terms => [
    (tr.termsUseTitle, tr.termsUseBody),
    (tr.legalDuringExam, tr.termsDuringBody),
    (tr.termsPowerTitle, tr.termsPowerBody),
    (tr.termsDecisionTitle, tr.termsDecisionBody),
  ];

  static List<(String, String)> get _help => [
    (tr.helpBeforeTitle, tr.helpBeforeBody),
    (tr.helpCameraTitle, tr.helpCameraBody),
    (tr.helpBatteryTitle, tr.helpBatteryBody),
    (tr.legalDuringExam, tr.helpDuringBody),
    (tr.helpOfflineTitle, tr.helpOfflineBody),
    (tr.helpNewPhoneTitle, tr.helpNewPhoneBody),
  ];

  @override
  Widget build(BuildContext context) {
    final (title, items) = switch (kind) {
      LegalKind.privacy => (tr.privacyPolicy, _privacy),
      LegalKind.terms => (tr.termsOfUse, _terms),
      LegalKind.help => (tr.help, _help),
    };
    return Scaffold(
      appBar: AppBar(title: Text(title)),
      body: ListView.separated(
        padding: const EdgeInsets.all(24),
        itemCount: items.length,
        separatorBuilder: (_, __) => const SizedBox(height: 20),
        itemBuilder: (_, i) => Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
          Text(items[i].$1, style: const TextStyle(fontWeight: FontWeight.w700, fontSize: 16)),
          const SizedBox(height: 6),
          Text(items[i].$2, style: const TextStyle(color: Nz.muted, height: 1.6)),
        ]),
      ),
    );
  }
}
