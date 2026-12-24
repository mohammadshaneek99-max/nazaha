import 'dart:convert';
import 'dart:io';

import 'package:flutter/widgets.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:nazaha/l10n/l10n.dart';
import 'package:nazaha/ui/student/student_words.dart';
import 'package:shared_preferences/shared_preferences.dart';

Map<String, dynamic> _arb(String language) =>
    jsonDecode(File('lib/l10n/app_$language.arb').readAsStringSync()) as Map<String, dynamic>;

Set<String> _keys(Map<String, dynamic> arb) => arb.keys.where((k) => !k.startsWith('@')).toSet();

/// Names a message fills in: `{name}`, and the head of `{count, plural, ...}`.
Set<String> _placeholders(Object? message) =>
    RegExp(r'\{([A-Za-z_]\w*)[,}]').allMatches(message as String).map((m) => m[1]!).toSet();

void main() {
  final ar = _arb('ar');
  final en = _arb('en');

  tearDown(() => AppLanguage.instance.use(AppLanguage.arabic));

  test('every text exists in both languages', () {
    expect(_keys(ar).difference(_keys(en)), isEmpty, reason: 'missing in app_en.arb');
    expect(_keys(en).difference(_keys(ar)), isEmpty, reason: 'missing in app_ar.arb');
  });

  test('no text is empty and both languages fill in the same names', () {
    for (final key in _keys(ar).intersection(_keys(en))) {
      expect((ar[key] as String).trim(), isNotEmpty, reason: key);
      expect((en[key] as String).trim(), isNotEmpty, reason: key);
      expect(_placeholders(en[key]), _placeholders(ar[key]), reason: key);
    }
  });

  test('English text has no Arabic letters left in it', () {
    final arabic = RegExp('[\u0600-\u06FF]');
    for (final key in _keys(en)) {
      expect(arabic.hasMatch(en[key] as String), isFalse, reason: key);
    }
  });

  test('the phone language picks Arabic or English', () {
    expect(AppLanguage.forDevice(const Locale('ar', 'JO')), AppLanguage.arabic);
    expect(AppLanguage.forDevice(const Locale('en', 'US')), AppLanguage.english);
    expect(AppLanguage.forDevice(const Locale('fr')), AppLanguage.english);
  });

  test('a chosen language is used and remembered', () async {
    SharedPreferences.setMockInitialValues({});
    await AppLanguage.instance.choose(AppLanguage.english);
    expect(tr.cancel, en['cancel']);

    AppLanguage.instance.use(null);
    await AppLanguage.instance.load();
    expect(AppLanguage.instance.locale, AppLanguage.english);
  });

  test('minutes are counted the way each language does', () {
    expect([for (final m in [0, 1, 2, 5, 11]) minutesLabel(m)],
        ['أقل من دقيقة', 'دقيقة واحدة', 'دقيقتان', '5 دقائق', '11 دقيقة']);
    AppLanguage.instance.use(AppLanguage.english);
    expect([for (final m in [0, 1, 2, 90]) minutesLabel(m)], ['less than a minute', '1 minute', '2 minutes', '90 minutes']);
    expect(clockTime(DateTime(2026, 12, 27, 13, 48)), '1:48 PM');
  });
}
