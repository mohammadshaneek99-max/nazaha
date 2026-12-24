import 'package:flutter/material.dart';

import '../../config.dart';
import '../../core/api.dart';
import '../../core/app_flow.dart';
import '../../core/push.dart';
import '../../core/session_store.dart';
import '../../l10n/l10n.dart';
import '../auth/permissions_screen.dart';
import '../owner/owner_screen.dart';
import '../student/record_screen.dart';
import '../theme.dart';
import '../widgets.dart';
import 'account_screen.dart';
import 'legal_screen.dart';
import 'visibility_screen.dart';

/// The side menu of both home screens. Student-only entries are left out for a proctor.
class AppMenu extends StatelessWidget {
  const AppMenu({super.key});

  @override
  Widget build(BuildContext context) {
    final acc = SessionStore.instance.current?.account;
    final student = acc?.isStudent == true;
    void open(Widget screen) => _push(context, screen);
    return Drawer(
      backgroundColor: Colors.white,
      shape: const RoundedRectangleBorder(),
      child: SafeArea(
        child: Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
          _header(acc),
          const Divider(),
          Expanded(
            child: ListView(padding: EdgeInsets.zero, children: [
              FutureBuilder<String?>(
                future: SessionStore.instance.ownerToken,
                builder: (c, snap) => snap.data == null
                    ? const SizedBox.shrink()
                    : _item(Icons.admin_panel_settings_outlined, tr.ownerPanel, () => open(const OwnerScreen())),
              ),
              if (student) _item(Icons.history_edu_outlined, tr.menuRecord, () => open(const RecordScreen())),
              _item(Icons.account_circle_outlined, tr.account, () => open(const AccountScreen())),
              if (student && AppConfig.fullLock)
                _item(Icons.lock_outline, tr.fullLockTitle, () => open(const PermissionsScreen())),
              if (student) _item(Icons.visibility_outlined, tr.visibilityTitle, () => open(const VisibilityScreen())),
              _item(Icons.privacy_tip_outlined, tr.privacyPolicy, () => open(const LegalScreen(kind: LegalKind.privacy))),
              _item(Icons.description_outlined, tr.termsOfUse, () => open(const LegalScreen(kind: LegalKind.terms))),
              _item(Icons.support_agent_outlined, tr.support, () => _support(context)),
              _item(Icons.help_outline, tr.help, () => open(const LegalScreen(kind: LegalKind.help))),
              _item(Icons.language, tr.language, () => _language(context)),
              _item(Icons.delete_outline, tr.deleteAccount, () => _delete(context), color: Nz.red),
              _item(Icons.logout, tr.signOut, () => _logout(context)),
            ]),
          ),
          Padding(
            padding: const EdgeInsets.all(20),
            child: Text(tr.menuFooter(acc?.institutionName ?? ''), style: const TextStyle(color: Nz.muted, fontSize: 12)),
          ),
        ]),
      ),
    );
  }

  Widget _header(Account? acc) => Padding(
        padding: const EdgeInsets.fromLTRB(20, 24, 20, 20),
        child: Row(children: [
          const Icon(Icons.person_outline, color: Nz.ink),
          const SizedBox(width: 10),
          Expanded(
            child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
              Text(acc?.fullName ?? '', style: const TextStyle(fontWeight: FontWeight.w700)),
              Text(acc?.number ?? acc?.email ?? '', style: const TextStyle(color: Nz.muted, fontSize: 13)),
            ]),
          ),
        ]),
      );

  Widget _item(IconData icon, String label, VoidCallback onTap, {Color color = Nz.ink}) => ListTile(
        leading: Icon(icon, color: color, size: 22),
        title: Text(label, style: TextStyle(color: color, fontSize: 15)),
        onTap: onTap,
      );

  void _push(BuildContext context, Widget screen) {
    Navigator.of(context).pop();
    Navigator.of(context).push(MaterialPageRoute(builder: (_) => screen));
  }

  void _support(BuildContext context) {
    final navigator = Navigator.of(context)..pop();
    showDialog<void>(
      context: navigator.context,
      builder: (c) => AlertDialog(
        title: Text(tr.support),
        content: Text(tr.supportBody),
        actions: [TextButton(onPressed: () => Navigator.pop(c), child: Text(tr.ok))],
      ),
    );
  }

  /// Each language is named in itself, so it can be found from the other one.
  void _language(BuildContext context) {
    final navigator = Navigator.of(context)..pop();
    showDialog<void>(
      context: navigator.context,
      builder: (c) => SimpleDialog(title: Text(tr.language), children: [
        for (final (locale, name) in const [(AppLanguage.arabic, 'العربية'), (AppLanguage.english, 'English')])
          ListTile(
            title: Text(name),
            trailing: AppLanguage.instance.locale == locale ? const Icon(Icons.check, color: Nz.navy) : null,
            onTap: () {
              Navigator.pop(c);
              AppLanguage.instance.choose(locale);
            },
          ),
      ]),
    );
  }

  Future<void> _logout(BuildContext context) async {
    final ok = await confirm(context, tr.signOut, tr.signOutBody, ok: tr.signOutShort);
    if (!ok) return;
    await Push.instance.unregister();
    await _revoke('nz_logout', SessionStore.instance.current?.token);
    await _revoke('nz_owner_logout', await SessionStore.instance.ownerToken);
    await signOutToLogin();
  }

  Future<void> _revoke(String fn, String? token) async {
    if (token == null) return;
    try {
      await Api.instance.rpc(fn, {'p_token': token});
    } catch (_) {
      // Signing out must work offline; the server token expires on its own.
    }
  }

  Future<void> _delete(BuildContext context) async {
    final student = SessionStore.instance.current!.account.isStudent;
    final ok = await confirm(
      context,
      tr.deleteAccount,
      student ? tr.deleteAccountBody : tr.deleteAccountStaffBody,
      ok: tr.deleteAccountConfirm,
      danger: true,
    );
    if (!ok || !context.mounted) return;
    try {
      await Api.instance.rpc('nz_delete_account', {'p_token': SessionStore.instance.current!.token});
      await signOutToLogin();
      final login = navKey.currentContext;
      if (login != null && login.mounted) showInfo(login, tr.deleteAccountDone);
    } catch (e) {
      if (!context.mounted) return;
      showInfo(context, _deleteError(e));
      // The open menu would cover the message.
      Navigator.of(context).pop();
    }
  }

  String _deleteError(Object e) {
    if (e is! ApiError) return errorText('NZ_UNKNOWN');
    if (e.network) return tr.deleteAccountOffline;
    return e.code == 'NZ_IN_EXAM' ? tr.deleteAccountInExam : e.message;
  }
}
