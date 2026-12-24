import 'package:flutter/material.dart';

import '../../l10n/l10n.dart';
import '../theme.dart';
import '../widgets.dart';

/// One university on the owner console: usage in the chosen period, the security-test switch and its admins.
class InstitutionCard extends StatelessWidget {
  /// A row of `institutions` as `nz_owner_overview` returns it.
  final Map<String, dynamic> institution;
  final ValueChanged<bool> onSecurityTest;
  final void Function(Map<String, dynamic> admin, bool active) onAdminActive;
  final VoidCallback onAddAdmin;

  const InstitutionCard({
    super.key,
    required this.institution,
    required this.onSecurityTest,
    required this.onAdminActive,
    required this.onAddAdmin,
  });

  @override
  Widget build(BuildContext context) {
    final i = institution;
    final demo = i['code'] == 'demo';
    final testing = i['security_test'] == true;
    final last = i['last_session_at'] == null ? tr.ownerNoExamsYet : tr.ownerLastExam(_date(i['last_session_at'] as String));
    return Padding(
      padding: const EdgeInsets.only(bottom: 12),
      child: NzCard(
        child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
          Row(children: [
            Expanded(child: Text(i['name'] as String, style: const TextStyle(fontWeight: FontWeight.w700, fontSize: 16))),
            if (demo) StatusPill(tr.ownerDemoBadge, color: Nz.amber),
            if (!demo && i['ms_enabled'] == true) const StatusPill('Microsoft', color: Nz.green),
          ]),
          const SizedBox(height: 4),
          Text('${i['code']}${i['email_domain'] != null ? ' · ${i['email_domain']}' : ''} · $last',
              style: const TextStyle(color: Nz.muted, fontSize: 12)),
          // A list tile paints on the nearest Material, which the card's own background would cover.
          Material(
            type: MaterialType.transparency,
            child: SwitchListTile(
              contentPadding: EdgeInsets.zero,
              dense: true,
              value: testing,
              activeColor: Nz.red,
              onChanged: onSecurityTest,
              title: Text(tr.securityTestMode),
              subtitle: Text(testing ? tr.securityTestOnHint : tr.securityTestOffHint,
                  style: TextStyle(fontSize: 12, color: testing ? Nz.red : Nz.muted)),
            ),
          ),
          const SizedBox(height: 4),
          Wrap(spacing: 16, runSpacing: 6, children: [
            _stat(tr.ownerStatStudents, i['students']),
            _stat(tr.ownerStatActive, i['active_students']),
            _stat(tr.ownerStatSessions, i['sessions']),
            _stat(tr.ownerStatViolations, i['violations']),
            _stat(tr.ownerStatProctors, i['proctors']),
          ]),
          if (!demo) ..._admins(),
        ]),
      ),
    );
  }

  List<Widget> _admins() {
    final admins = (institution['admins'] as List? ?? []).map((e) => Map<String, dynamic>.from(e as Map)).toList();
    return [
      const Divider(height: 24),
      Text(tr.ownerAdmins, style: const TextStyle(fontWeight: FontWeight.w600)),
      const SizedBox(height: 6),
      if (admins.isEmpty) Text(tr.ownerNoAdmin, style: const TextStyle(color: Nz.muted, fontSize: 13)),
      for (final a in admins)
        Row(children: [
          Expanded(
            child: Text('${a['full_name']}${a['role'] == 'dean' ? ' (${tr.roleFacultyOfficer})' : ''}\n${a['email'] ?? ''}',
                style: const TextStyle(fontSize: 13)),
          ),
          Switch(value: a['active'] == true, onChanged: (on) => onAdminActive(a, on)),
        ]),
      Align(
        alignment: AlignmentDirectional.centerStart,
        child: TextButton.icon(
          onPressed: onAddAdmin,
          icon: const Icon(Icons.person_add_alt, size: 18),
          label: Text(tr.ownerAddAdmin),
        ),
      ),
    ];
  }

  Widget _stat(String label, Object? value) => Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
        Text('${value ?? 0}', style: const TextStyle(fontWeight: FontWeight.w700, fontSize: 16)),
        Text(label, style: const TextStyle(color: Nz.muted, fontSize: 11)),
      ]);

  static String _date(String iso) {
    final d = DateTime.tryParse(iso)?.toLocal();
    return d == null ? '' : '${d.day}/${d.month}/${d.year}';
  }
}
