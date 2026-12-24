import 'package:flutter/material.dart';

import '../../config.dart';
import '../../core/api.dart';
import '../../core/app_flow.dart';
import '../../core/device_meta.dart';
import '../../core/lock_bridge.dart';
import '../../core/session_store.dart';
import '../theme.dart';
import '../widgets.dart';

/// First-time activation with the code issued by the institution.
class ActivateScreen extends StatefulWidget {
  final String? number;
  final String institution;
  const ActivateScreen({super.key, this.number, this.institution = AppConfig.institution});
  @override
  State<ActivateScreen> createState() => _ActivateScreenState();
}

class _ActivateScreenState extends State<ActivateScreen> {
  late final _num = TextEditingController(text: widget.number);
  final _code = TextEditingController();
  final _pw = TextEditingController();
  final _pw2 = TextEditingController();
  bool _busy = false;

  @override
  void dispose() {
    _num.dispose();
    _code.dispose();
    _pw.dispose();
    _pw2.dispose();
    super.dispose();
  }

  Future<void> _submit() async {
    if (_pw.text != _pw2.text) {
      showInfo(context, 'كلمتا المرور غير متطابقتين');
      return;
    }
    setState(() => _busy = true);
    try {
      final res = await Api.instance.rpc('nz_activate', {
        'p_institution': widget.institution,
        'p_number': latinDigits(_num.text.trim()),
        'p_verify_code': latinDigits(_code.text.trim()),
        'p_new_password': _pw.text,
        'p_device': await deviceMeta(),
      });
      final s = await SessionStore.instance.saveLogin(Map<String, dynamic>.from(res as Map));
      await LockBridge.instance.configure(s.token);
      final next = await homeFor(s);
      if (!mounted) return;
      Navigator.of(context).pushAndRemoveUntil(MaterialPageRoute(builder: (_) => next), (_) => false);
    } catch (e) {
      if (mounted) showError(context, e);
    } finally {
      if (mounted) setState(() => _busy = false);
    }
  }

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      appBar: AppBar(title: const Text('تفعيل الحساب')),
      body: SafeArea(
        child: ListView(padding: const EdgeInsets.all(24), children: [
          const Text('مرة واحدة فقط', style: TextStyle(fontSize: 22, fontWeight: FontWeight.w700)),
          const SizedBox(height: 6),
          const Text('أدخل رقمك الجامعي ورمز التفعيل الذي زوّدتك به الجامعة، ثم اختر كلمة مرور لنزاهة. لا تستعمل كلمة مرور الجامعة.',
              style: TextStyle(color: Nz.muted, height: 1.5)),
          const SizedBox(height: 24),
          TextField(controller: _num, keyboardType: TextInputType.number, decoration: const InputDecoration(labelText: 'الرقم الجامعي')),
          const SizedBox(height: 12),
          TextField(
            controller: _code,
            autocorrect: false,
            textCapitalization: TextCapitalization.characters,
            textDirection: TextDirection.ltr,
            decoration: const InputDecoration(labelText: 'رمز التفعيل', helperText: '10 أحرف وأرقام، بيشتغل مرة واحدة'),
          ),
          const SizedBox(height: 12),
          TextField(controller: _pw, obscureText: true, decoration: const InputDecoration(labelText: 'كلمة مرور نزاهة (8 أحرف على الأقل)')),
          const SizedBox(height: 12),
          TextField(controller: _pw2, obscureText: true, decoration: const InputDecoration(labelText: 'تأكيد كلمة المرور')),
          const SizedBox(height: 24),
          PrimaryButton('تفعيل', busy: _busy, onPressed: _submit),
        ]),
      ),
    );
  }
}
