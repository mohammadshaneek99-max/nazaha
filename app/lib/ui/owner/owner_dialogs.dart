import 'package:flutter/material.dart';

import '../theme.dart';

/// Asks for a university to add. Answers the arguments of `nz_owner_create_institution`, or null when cancelled.
Future<Map<String, dynamic>?> askNewInstitution(BuildContext context) async {
  final name = TextEditingController(), code = TextEditingController();
  final domain = TextEditingController(), tenant = TextEditingController();
  final saved = await _form(context, 'جامعة جديدة', [
    _field(name, 'اسم الجامعة', 'جامعة اليرموك'),
    _field(code, 'رمز قصير بالإنجليزي', 'yu', ltr: true),
    _field(domain, 'نطاق إيميل الجامعة', 'yu.edu.jo', ltr: true),
    _field(tenant, 'معرّف Microsoft للجامعة (اختياري)', 'xxxxxxxx-xxxx-…', ltr: true),
  ]);
  if (!saved) return null;
  return {
    'p_code': code.text.trim(),
    'p_name': name.text.trim(),
    'p_email_domain': domain.text.trim(),
    'p_ms_tenant': tenant.text.trim(),
    'p_auto_enroll': true,
  };
}

/// Asks for an admin of [institution]. Answers the arguments of `nz_owner_add_admin`, or null when cancelled.
Future<Map<String, dynamic>?> askNewAdmin(BuildContext context, Map<String, dynamic> institution) async {
  final name = TextEditingController(), email = TextEditingController();
  final saved = await _form(context, 'مدير لـ ${institution['name']}', [
    _field(name, 'الاسم', 'د. فلان'),
    _field(email, 'الإيميل الجامعي', 'name@${institution['email_domain'] ?? 'uni.edu.jo'}', ltr: true),
    const Text('بيدخل لوحة الجامعة بحساب Microsoft بنفس الإيميل، وأول مرة بيفعّل التحقق بخطوتين.',
        style: TextStyle(color: Nz.muted, fontSize: 12)),
  ]);
  if (!saved) return null;
  return {'p_institution': institution['id'], 'p_full_name': name.text.trim(), 'p_email': email.text.trim()};
}

Widget _field(TextEditingController controller, String label, String hint, {bool ltr = false}) => Padding(
      padding: const EdgeInsets.only(bottom: 10),
      child: TextField(
        controller: controller,
        textDirection: ltr ? TextDirection.ltr : null,
        decoration: InputDecoration(labelText: label, hintText: hint, hintTextDirection: ltr ? TextDirection.ltr : null),
      ),
    );

Future<bool> _form(BuildContext context, String title, List<Widget> fields) async {
  final saved = await showDialog<bool>(
    context: context,
    builder: (c) => AlertDialog(
      title: Text(title),
      content: SingleChildScrollView(child: Column(mainAxisSize: MainAxisSize.min, children: fields)),
      actions: [
        TextButton(onPressed: () => Navigator.pop(c, false), child: const Text('إلغاء')),
        FilledButton(onPressed: () => Navigator.pop(c, true), child: const Text('حفظ')),
      ],
    ),
  );
  return saved == true;
}
