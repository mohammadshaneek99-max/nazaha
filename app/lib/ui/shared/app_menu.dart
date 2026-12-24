import 'package:flutter/material.dart';

import '../../core/api.dart';
import '../../core/app_flow.dart';
import '../../core/session_store.dart';
import '../auth/permissions_screen.dart';
import '../owner/owner_screen.dart';
import '../student/record_screen.dart';
import '../theme.dart';
import '../widgets.dart';
import 'legal_screen.dart';
import 'visibility_screen.dart';

class AppMenu extends StatelessWidget {
  const AppMenu({super.key});

  @override
  Widget build(BuildContext context) {
    final acc = SessionStore.instance.current?.account;
    return Drawer(
      backgroundColor: Colors.white,
      shape: const RoundedRectangleBorder(),
      child: SafeArea(
        child: Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
          Padding(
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
          ),
          const Divider(),
          Expanded(
            child: ListView(padding: EdgeInsets.zero, children: [
              FutureBuilder<String?>(
                future: SessionStore.instance.ownerToken,
                builder: (c, snap) => snap.data == null
                    ? const SizedBox.shrink()
                    : _item(context, Icons.admin_panel_settings_outlined, 'لوحة المالك', () => _push(context, const OwnerScreen())),
              ),
              if (acc?.isStudent == true)
                _item(context, Icons.history_edu_outlined, 'سجل امتحاناتي والاعتراض', () => _push(context, const RecordScreen())),
              _item(context, Icons.account_circle_outlined, 'الحساب', () => _push(context, const AccountScreen())),
              if (acc?.isStudent == true && Theme.of(context).platform == TargetPlatform.android)
                _item(context, Icons.lock_outline, 'القفل الكامل (اختياري)', () => _push(context, const PermissionsScreen())),
              if (acc?.isStudent == true)
                _item(context, Icons.visibility_outlined, 'شو بينشاف وشو لا', () => _push(context, const VisibilityScreen())),
              _item(context, Icons.privacy_tip_outlined, 'سياسة الخصوصية', () => _push(context, const LegalScreen(kind: LegalKind.privacy))),
              _item(context, Icons.description_outlined, 'شروط الاستخدام', () => _push(context, const LegalScreen(kind: LegalKind.terms))),
              _item(context, Icons.support_agent_outlined, 'الدعم الفني', () {
                final navigator = Navigator.of(context)..pop();
                showDialog<void>(
                  context: navigator.context,
                  builder: (c) => AlertDialog(
                    title: const Text('الدعم الفني'),
                    content: const Text('الدعم الفني لنزاهة عن طريق جامعتك. إذا واجهتك مشكلة بالدخول أو بالتطبيق، راسل الدعم الفني في جامعتك واذكر رقمك الجامعي ونوع جوالك.'),
                    actions: [TextButton(onPressed: () => Navigator.pop(c), child: const Text('تمام'))],
                  ),
                );
              }),
              _item(context, Icons.help_outline, 'المساعدة', () => _push(context, const LegalScreen(kind: LegalKind.help))),
              _item(context, Icons.delete_outline, 'حذف الحساب', () => _delete(context), color: Nz.red),
              _item(context, Icons.logout, 'تسجيل الخروج', () => _logout(context)),
            ]),
          ),
          Padding(
            padding: const EdgeInsets.all(20),
            child: Text('نزاهة · ${acc?.institutionName ?? ''}', style: const TextStyle(color: Nz.muted, fontSize: 12)),
          ),
        ]),
      ),
    );
  }

  Widget _item(BuildContext c, IconData i, String t, VoidCallback onTap, {Color color = Nz.ink}) => ListTile(
        leading: Icon(i, color: color, size: 22),
        title: Text(t, style: TextStyle(color: color, fontSize: 15)),
        onTap: onTap,
      );

  void _push(BuildContext c, Widget w) {
    Navigator.of(c).pop();
    Navigator.of(c).push(MaterialPageRoute(builder: (_) => w));
  }

  Future<void> _logout(BuildContext context) async {
    final ok = await confirm(context, 'تسجيل الخروج', 'ستحتاج لتسجيل الدخول مرة أخرى قبل الامتحان.', ok: 'خروج');
    if (!ok) return;
    final t = SessionStore.instance.current?.token;
    if (t != null) {
      try {
        await Api.instance.rpc('nz_logout', {'p_token': t});
      } catch (_) {
        // Signing out must work offline; the server token expires on its own.
      }
    }
    final ot = await SessionStore.instance.ownerToken;
    if (ot != null) {
      try {
        await Api.instance.rpc('nz_owner_logout', {'p_token': ot});
      } catch (_) {
        // Same as above.
      }
    }
    await signOutToLogin();
  }

  Future<void> _delete(BuildContext context) async {
    final ok = await confirm(
      context,
      'حذف الحساب',
      'سيتم إيقاف حسابك وحذف بيانات الدخول وربط الجهاز. سجلات الامتحانات السابقة تبقى لدى الجامعة حسب أنظمتها.',
      ok: 'حذف نهائياً',
      danger: true,
    );
    if (!ok || !context.mounted) return;
    try {
      await Api.instance.rpc('nz_delete_account', {'p_token': SessionStore.instance.current!.token});
      await signOutToLogin();
    } catch (e) {
      if (!context.mounted) return;
      showError(context, e);
      // The open menu would cover the message.
      Navigator.of(context).pop();
    }
  }
}

class AccountScreen extends StatefulWidget {
  const AccountScreen({super.key});
  @override
  State<AccountScreen> createState() => _AccountScreenState();
}

class _AccountScreenState extends State<AccountScreen> {
  final _old = TextEditingController();
  final _new = TextEditingController();
  final _account = SessionStore.instance.current!.account;
  bool _busy = false;

  @override
  void dispose() {
    _old.dispose();
    _new.dispose();
    super.dispose();
  }

  Future<void> _change() async {
    setState(() => _busy = true);
    try {
      await Api.instance.rpc('nz_change_password', {
        'p_token': SessionStore.instance.current!.token,
        'p_old': _old.text,
        'p_new': _new.text,
      });
      _old.clear();
      _new.clear();
      if (mounted) showInfo(context, 'تم تغيير كلمة المرور');
    } catch (e) {
      if (mounted) showError(context, e);
    } finally {
      if (mounted) setState(() => _busy = false);
    }
  }

  @override
  Widget build(BuildContext context) {
    Widget row(String k, String? v) => Padding(
          padding: const EdgeInsets.symmetric(vertical: 10),
          child: Row(children: [
            SizedBox(width: 110, child: Text(k, style: const TextStyle(color: Nz.muted))),
            Expanded(child: Text(v ?? '—', style: const TextStyle(fontWeight: FontWeight.w500))),
          ]),
        );
    return Scaffold(
      appBar: AppBar(title: const Text('الحساب')),
      body: ListView(padding: const EdgeInsets.all(24), children: [
        row('الاسم', _account.fullName),
        const Divider(),
        row('الرقم الجامعي', _account.number),
        const Divider(),
        row('الكلية', _account.faculty),
        const Divider(),
        row('الجامعة', _account.institutionName),
        const SizedBox(height: 32),
        const Text('تغيير كلمة مرور نزاهة', style: TextStyle(fontWeight: FontWeight.w700, fontSize: 16)),
        const SizedBox(height: 4),
        const Text('لمن بيدخل بالرقم الجامعي. إذا بتدخل بحساب مايكروسوفت، كلمة مرورك بتتغيّر من الجامعة.',
            style: TextStyle(color: Nz.muted, fontSize: 13, height: 1.5)),
        const SizedBox(height: 12),
        TextField(controller: _old, obscureText: true, decoration: const InputDecoration(labelText: 'كلمة المرور الحالية')),
        const SizedBox(height: 12),
        TextField(controller: _new, obscureText: true, decoration: const InputDecoration(labelText: 'كلمة المرور الجديدة')),
        const SizedBox(height: 16),
        SecondaryButton('حفظ', busy: _busy, onPressed: _change),
      ]),
    );
  }
}
