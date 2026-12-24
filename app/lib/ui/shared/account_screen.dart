import 'package:flutter/material.dart';

import '../../core/api.dart';
import '../../core/session_store.dart';
import '../theme.dart';
import '../widgets.dart';

/// Who is signed in, and the password change for accounts that sign in by number.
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

  Widget _row(String label, String? value) => Padding(
        padding: const EdgeInsets.symmetric(vertical: 10),
        child: Row(children: [
          SizedBox(width: 110, child: Text(label, style: const TextStyle(color: Nz.muted))),
          Expanded(child: Text(value ?? '—', style: const TextStyle(fontWeight: FontWeight.w500))),
        ]),
      );

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      appBar: AppBar(title: const Text('الحساب')),
      body: ListView(padding: const EdgeInsets.all(24), children: [
        _row('الاسم', _account.fullName),
        const Divider(),
        _row('الرقم الجامعي', _account.number),
        const Divider(),
        _row('الكلية', _account.faculty),
        const Divider(),
        _row('الجامعة', _account.institutionName),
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
