import 'package:flutter/material.dart';

import '../../config.dart';
import '../../core/api.dart';
import '../../core/app_flow.dart';
import '../../core/device_meta.dart';
import '../../core/remote_config.dart';
import '../../core/session_store.dart';
import '../theme.dart';
import '../widgets.dart';
import 'institution_card.dart';
import 'owner_dialogs.dart';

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
      final r = await Api.instance.rpc('nz_owner_overview', {'p_token': t, 'p_from': _isoDay(from), 'p_to': _isoDay(to)});
      await RemoteConfig.refresh();
      // A slower answer for another period must not replace the chosen one.
      if (mounted && days == _days) setState(() => _data = Map<String, dynamic>.from(r as Map));
    } catch (e) {
      if (!mounted) return;
      if (e is ApiError && e.code == 'NZ_FORBIDDEN') await SessionStore.instance.clearOwner();
      setState(() => _error = e);
    }
  }

  static String _isoDay(DateTime d) =>
      '${d.year}-${d.month.toString().padLeft(2, '0')}-${d.day.toString().padLeft(2, '0')}';

  /// Runs an owner function, says [ok] and reloads the figures.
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
      final next = await startSession(Map<String, dynamic>.from(res as Map));
      if (!mounted) return;
      Navigator.of(context).pushAndRemoveUntil(MaterialPageRoute(builder: (_) => next), (_) => false);
    } catch (e) {
      if (mounted) showError(context, e);
    } finally {
      if (mounted) setState(() => _demoBusy = false);
    }
  }

  Future<void> _setDemoButton(bool on) => _call('nz_owner_set_demo_button', {'p_enabled': on},
      on ? 'زر التجربة ظاهر هلأ بشاشة الدخول' : 'زر التجربة مخفي عن الكل');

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
              : RefreshIndicator(onRefresh: _load, child: _overview(_data!)),
    );
  }

  Widget _overview(Map<String, dynamic> data) {
    final list = (data['institutions'] as List?)?.map((e) => Map<String, dynamic>.from(e as Map)).toList() ?? [];
    // The demo university is listed but never counted or billed.
    final real = list.where((i) => i['code'] != 'demo').toList();
    int sum(String k) => real.fold<int>(0, (a, i) => a + ((i[k] as num?)?.toInt() ?? 0));

    return ListView(padding: const EdgeInsets.fromLTRB(16, 12, 16, 96), children: [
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
      for (final i in list)
        InstitutionCard(
          institution: i,
          onSecurityTest: (on) => _setSecurityTest(i, on),
          onAdminActive: _setAdminActive,
          onAddAdmin: () => _addAdmin(i),
        ),
    ]);
  }

  String get _errorText {
    final e = _error;
    if (e is! ApiError) return 'صار خطأ';
    return e.code == 'NZ_FORBIDDEN' ? 'انتهت جلسة المالك. اطلع من التطبيق وادخل من جديد بحساب Microsoft.' : e.message;
  }

  Widget _errorView() => Center(
        child: Padding(
          padding: const EdgeInsets.all(24),
          child: Column(mainAxisSize: MainAxisSize.min, children: [
            const Icon(Icons.lock_outline, size: 40, color: Nz.muted),
            const SizedBox(height: 12),
            Text(_errorText, textAlign: TextAlign.center),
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

  Future<void> _setSecurityTest(Map<String, dynamic> i, bool on) => _call(
      'nz_owner_set_security_test',
      {'p_institution': i['id'], 'p_enabled': on},
      on ? 'وضع الاختبار الأمني شغّال على ${i['name']}' : 'النظام صارم على ${i['name']}');

  Future<void> _setAdminActive(Map<String, dynamic> admin, bool on) =>
      _call('nz_owner_set_admin_active', {'p_account': admin['id'], 'p_active': on}, on ? 'تم التفعيل' : 'تم الإيقاف');

  Future<void> _addInstitution() async {
    final args = await askNewInstitution(context);
    if (args != null) await _call('nz_owner_create_institution', args, 'انضافت الجامعة');
  }

  Future<void> _addAdmin(Map<String, dynamic> i) async {
    final args = await askNewAdmin(context, i);
    if (args != null) await _call('nz_owner_add_admin', args, 'انضاف المدير');
  }
}
