import 'package:flutter/material.dart';

import '../../config.dart';
import '../../core/api.dart';
import '../../core/app_flow.dart';
import '../../core/device_meta.dart';
import '../../core/lock_bridge.dart';
import '../../core/remote_config.dart';
import '../../core/session_store.dart';
import '../theme.dart';
import '../widgets.dart';

/// Platform-owner console: usage per institution, the basis for billing.
/// Uses its own owner token, separate from the signed-in account.
class OwnerScreen extends StatefulWidget {
  const OwnerScreen({super.key});

  @override
  State<OwnerScreen> createState() => _OwnerScreenState();
}

class _OwnerScreenState extends State<OwnerScreen> {
  Map<String, dynamic>? _data;
  Object? _error;
  int _days = 120;
  bool _demoBusy = false;

  @override
  void initState() {
    super.initState();
    _load();
  }

  Future<String?> _token() => SessionStore.instance.ownerToken;

  Future<void> _load() async {
    final days = _days;
    setState(() => _error = null);
    try {
      final t = await _token();
      if (t == null) throw ApiError('NZ_FORBIDDEN');
      final to = DateTime.now();
      final from = to.subtract(Duration(days: days));
      String d(DateTime x) => '${x.year}-${x.month.toString().padLeft(2, '0')}-${x.day.toString().padLeft(2, '0')}';
      final r = await Api.instance.rpc('nz_owner_overview', {'p_token': t, 'p_from': d(from), 'p_to': d(to)});
      await RemoteConfig.refresh();
      // A slower answer for another period must not replace the chosen one.
      if (mounted && days == _days) setState(() => _data = Map<String, dynamic>.from(r as Map));
    } catch (e) {
      if (!mounted) return;
      if (e is ApiError && e.code == 'NZ_FORBIDDEN') await SessionStore.instance.clearOwner();
      setState(() => _error = e);
    }
  }

  Future<void> _call(String fn, Map<String, dynamic> args, String ok) async {
    try {
      final t = await _token();
      await Api.instance.rpc(fn, {'p_token': t, ...args});
      if (mounted) showInfo(context, ok);
      await _load();
    } catch (e) {
      if (mounted) showError(context, e);
    }
  }

  Future<void> _openDemo(String role) async {
    final ok = await confirm(
      context,
      role == 'proctor' ? 'التجربة كمراقب' : 'التجربة كطالب',
      'رح تفوت على الجامعة التجريبية (بيانات وهمية وبوتات)، وبتطلع من حسابك الحالي. '
          'لما تخلص اطلع من القائمة وادخل من جديد بحساب Microsoft.',
      ok: 'افتح التجربة',
    );
    if (!ok || !mounted) return;
    setState(() => _demoBusy = true);
    try {
      final t = await _token();
      final res = await Api.instance.rpc('nz_owner_demo_login', {'p_token': t, 'p_role': role, 'p_device': await deviceMeta()});
      final s = await SessionStore.instance.saveLogin(Map<String, dynamic>.from(res as Map));
      await LockBridge.instance.configure(s.token);
      final next = await homeFor(s);
      if (!mounted) return;
      Navigator.of(context).pushAndRemoveUntil(MaterialPageRoute(builder: (_) => next), (_) => false);
    } catch (e) {
      if (mounted) showError(context, e);
    } finally {
      if (mounted) setState(() => _demoBusy = false);
    }
  }

  Future<void> _setDemoButton(bool on) async {
    await _call('nz_owner_set_demo_button', {'p_enabled': on},
        on ? 'زر التجربة ظاهر هلأ بشاشة الدخول' : 'زر التجربة مخفي عن الكل');
  }

  Widget _demoCard() => NzCard(
        child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
          const Text('تجربة', style: TextStyle(fontSize: 16, fontWeight: FontWeight.w700)),
          const SizedBox(height: 4),
          const Text('جامعة تجريبية فيها بوتات، للعرض. ما بتلمس بيانات أي جامعة حقيقية.',
              style: TextStyle(color: Nz.muted, fontSize: 12.5)),
          const SizedBox(height: 12),
          Row(children: [
            Expanded(
              child: SecondaryButton('كمراقب مع البوتات',
                  icon: Icons.badge_outlined, onPressed: _demoBusy ? null : () => _openDemo('proctor')),
            ),
            const SizedBox(width: 10),
            Expanded(
              child: SecondaryButton('كطالب',
                  icon: Icons.school_outlined, onPressed: _demoBusy ? null : () => _openDemo('student')),
            ),
          ]),
          const Divider(height: 24),
          // A list tile paints on the nearest Material, which the card's own background would cover.
          Material(
            type: MaterialType.transparency,
            child: SwitchListTile(
              contentPadding: EdgeInsets.zero,
              value: AppConfig.demoButton,
              onChanged: _setDemoButton,
              title: const Text('زر التجربة بشاشة الدخول'),
              subtitle: const Text('شغّله وقت مراجعة Apple أو عرض، وطفّيه بعدها. بيتطبّق فوراً على كل الأجهزة.',
                  style: TextStyle(fontSize: 12)),
            ),
          ),
        ]),
      );

  @override
  Widget build(BuildContext context) {
    final list = (_data?['institutions'] as List?)?.map((e) => Map<String, dynamic>.from(e as Map)).toList() ?? [];
    final real = list.where((i) => i['code'] != 'demo').toList();
    int sum(String k) => real.fold<int>(0, (a, i) => a + ((i[k] as num?)?.toInt() ?? 0));

    return Scaffold(
      backgroundColor: Nz.surface,
      appBar: AppBar(
        title: const Text('لوحة المالك'),
        actions: [IconButton(tooltip: 'تحديث', onPressed: _load, icon: const Icon(Icons.refresh))],
      ),
      floatingActionButton: FloatingActionButton.extended(
        onPressed: _addInstitution,
        backgroundColor: Nz.navy,
        foregroundColor: Colors.white,
        icon: const Icon(Icons.add),
        label: const Text('جامعة جديدة'),
      ),
      body: _error != null
          ? _errorView()
          : _data == null
              ? const Center(child: CircularProgressIndicator())
              : RefreshIndicator(
                  onRefresh: _load,
                  child: ListView(padding: const EdgeInsets.fromLTRB(16, 12, 16, 96), children: [
                    _periodPicker(),
                    const SizedBox(height: 12),
                    Row(children: [
                      _kpi('${real.length}', 'جامعة'),
                      const SizedBox(width: 8),
                      _kpi('${sum('active_students')}', 'طالب استخدمه'),
                      const SizedBox(width: 8),
                      _kpi('${sum('sessions')}', 'جلسة امتحان'),
                    ]),
                    const SizedBox(height: 6),
                    const Text('«طالب استخدمه» = طلاب دخلوا امتحان واحد على الأقل بالفترة. هاد الرقم اللي بتبني عليه فاتورة التأجير.',
                        style: TextStyle(color: Nz.muted, fontSize: 12)),
                    const SizedBox(height: 16),
                    _demoCard(),
                    const SizedBox(height: 12),
                    for (final i in list) _institutionCard(i),
                  ]),
                ),
    );
  }

  Widget _errorView() => Center(
        child: Padding(
          padding: const EdgeInsets.all(24),
          child: Column(mainAxisSize: MainAxisSize.min, children: [
            const Icon(Icons.lock_outline, size: 40, color: Nz.muted),
            const SizedBox(height: 12),
            Text(
              _error is ApiError && (_error as ApiError).code == 'NZ_FORBIDDEN'
                  ? 'انتهت جلسة المالك. اطلع من التطبيق وادخل من جديد بحساب Microsoft.'
                  : (_error is ApiError ? (_error as ApiError).message : 'صار خطأ'),
              textAlign: TextAlign.center,
            ),
            const SizedBox(height: 16),
            SecondaryButton('حاول مرة ثانية', onPressed: _load),
          ]),
        ),
      );

  Widget _periodPicker() => Wrap(spacing: 8, children: [
        for (final e in const [(30, 'شهر'), (120, 'فصل'), (365, 'سنة')])
          ChoiceChip(
            label: Text(e.$2),
            selected: _days == e.$1,
            onSelected: (_) {
              setState(() => _days = e.$1);
              _load();
            },
          ),
      ]);

  Widget _kpi(String v, String l) => Expanded(
        child: NzCard(
          padding: const EdgeInsets.symmetric(vertical: 14, horizontal: 12),
          child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
            Text(v, style: const TextStyle(fontSize: 24, fontWeight: FontWeight.w700)),
            Text(l, style: const TextStyle(color: Nz.muted, fontSize: 12)),
          ]),
        ),
      );

  Widget _institutionCard(Map<String, dynamic> i) {
    final admins = (i['admins'] as List? ?? []).map((e) => Map<String, dynamic>.from(e as Map)).toList();
    final last = i['last_session_at'] == null ? 'ولا امتحان لهلأ' : 'آخر امتحان: ${_date(i['last_session_at'] as String)}';
    final demo = i['code'] == 'demo';
    return Padding(
      padding: const EdgeInsets.only(bottom: 12),
      child: NzCard(
        child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
          Row(children: [
            Expanded(child: Text(i['name'] as String, style: const TextStyle(fontWeight: FontWeight.w700, fontSize: 16))),
            if (demo) const StatusPill('تجريبية', color: Nz.amber),
            if (!demo && i['ms_enabled'] == true) const StatusPill('Microsoft', color: Nz.green),
          ]),
          const SizedBox(height: 4),
          Text('${i['code']}${i['email_domain'] != null ? ' · ${i['email_domain']}' : ''} · $last',
              style: const TextStyle(color: Nz.muted, fontSize: 12)),
          Material(
            type: MaterialType.transparency,
            child: SwitchListTile(
              contentPadding: EdgeInsets.zero,
              dense: true,
              value: i['security_test'] == true,
              activeColor: Nz.red,
              onChanged: (on) => _call('nz_owner_set_security_test', {'p_institution': i['id'], 'p_enabled': on},
                  on ? 'وضع الاختبار الأمني شغّال على ${i['name']}' : 'النظام صارم على ${i['name']}'),
              title: const Text('وضع الاختبار الأمني'),
              subtitle: Text(
                  i['security_test'] == true ? 'شغّال: لازم ينطفي قبل أي امتحان حقيقي' : 'مطفي: النظام صارم',
                  style: TextStyle(fontSize: 12, color: i['security_test'] == true ? Nz.red : Nz.muted)),
            ),
          ),
          const SizedBox(height: 4),
          Wrap(spacing: 16, runSpacing: 6, children: [
            _stat('طلاب مسجّلين', i['students']),
            _stat('استخدموه بالفترة', i['active_students']),
            _stat('جلسات', i['sessions']),
            _stat('مخالفات', i['violations']),
            _stat('مراقبين', i['proctors']),
          ]),
          if (!demo) ...[
            const Divider(height: 24),
            const Text('مدراء الجامعة', style: TextStyle(fontWeight: FontWeight.w600)),
            const SizedBox(height: 6),
            if (admins.isEmpty) const Text('ما في مدير لهلأ', style: TextStyle(color: Nz.muted, fontSize: 13)),
            for (final a in admins)
              Row(children: [
                Expanded(
                  child: Text('${a['full_name']}${a['role'] == 'dean' ? ' (مسؤول كلية)' : ''}\n${a['email'] ?? ''}',
                      style: const TextStyle(fontSize: 13)),
                ),
                Switch(
                  value: a['active'] == true,
                  onChanged: (v) => _call('nz_owner_set_admin_active', {'p_account': a['id'], 'p_active': v},
                      v ? 'تم التفعيل' : 'تم الإيقاف'),
                ),
              ]),
            Align(
              alignment: AlignmentDirectional.centerStart,
              child: TextButton.icon(
                onPressed: () => _addAdmin(i),
                icon: const Icon(Icons.person_add_alt, size: 18),
                label: const Text('إضافة مدير'),
              ),
            ),
          ],
        ]),
      ),
    );
  }

  Widget _stat(String l, Object? v) => Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
        Text('${v ?? 0}', style: const TextStyle(fontWeight: FontWeight.w700, fontSize: 16)),
        Text(l, style: const TextStyle(color: Nz.muted, fontSize: 11)),
      ]);

  String _date(String iso) {
    final d = DateTime.tryParse(iso)?.toLocal();
    return d == null ? '' : '${d.day}/${d.month}/${d.year}';
  }

  Future<void> _addInstitution() async {
    final name = TextEditingController(), code = TextEditingController(), dom = TextEditingController(), ten = TextEditingController();
    final ok = await _form('جامعة جديدة', [
      _field(name, 'اسم الجامعة', 'جامعة اليرموك'),
      _field(code, 'رمز قصير بالإنجليزي', 'yu', ltr: true),
      _field(dom, 'نطاق إيميل الجامعة', 'yu.edu.jo', ltr: true),
      _field(ten, 'معرّف Microsoft للجامعة (اختياري)', 'xxxxxxxx-xxxx-…', ltr: true),
    ]);
    if (ok != true) return;
    await _call('nz_owner_create_institution', {
      'p_code': code.text.trim(),
      'p_name': name.text.trim(),
      'p_email_domain': dom.text.trim(),
      'p_ms_tenant': ten.text.trim(),
      'p_auto_enroll': true,
    }, 'انضافت الجامعة');
  }

  Future<void> _addAdmin(Map<String, dynamic> i) async {
    final name = TextEditingController(), mail = TextEditingController();
    final ok = await _form('مدير لـ ${i['name']}', [
      _field(name, 'الاسم', 'د. فلان'),
      _field(mail, 'الإيميل الجامعي', 'name@${i['email_domain'] ?? 'uni.edu.jo'}', ltr: true),
      const Text('بيدخل لوحة الجامعة بحساب Microsoft بنفس الإيميل، وأول مرة بيفعّل التحقق بخطوتين.',
          style: TextStyle(color: Nz.muted, fontSize: 12)),
    ]);
    if (ok != true) return;
    await _call('nz_owner_add_admin', {'p_institution': i['id'], 'p_full_name': name.text.trim(), 'p_email': mail.text.trim()},
        'انضاف المدير');
  }

  Widget _field(TextEditingController c, String label, String hint, {bool ltr = false}) => Padding(
        padding: const EdgeInsets.only(bottom: 10),
        child: TextField(
          controller: c,
          textDirection: ltr ? TextDirection.ltr : null,
          decoration: InputDecoration(labelText: label, hintText: hint, hintTextDirection: ltr ? TextDirection.ltr : null),
        ),
      );

  Future<bool?> _form(String title, List<Widget> fields) => showDialog<bool>(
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
}
