import 'dart:ui';

import 'package:flutter/foundation.dart';
import 'package:shared_preferences/shared_preferences.dart';

import 'app_localizations.dart';

export 'app_localizations.dart' show AppLocalizations;

/// The app's language: the phone's own until the user picks one in the menu.
class AppLanguage extends ChangeNotifier {
  AppLanguage._();
  static final AppLanguage instance = AppLanguage._();

  static const arabic = Locale('ar');
  static const english = Locale('en');
  static const _key = 'language';

  Locale? _chosen;

  Locale get locale => _chosen ?? forDevice(PlatformDispatcher.instance.locale);

  /// Arabic on a phone set to any Arabic, English on every other.
  static Locale forDevice(Locale device) => device.languageCode == 'ar' ? arabic : english;

  Future<void> load() async {
    final saved = (await SharedPreferences.getInstance()).getString(_key);
    _chosen = switch (saved) { 'ar' => arabic, 'en' => english, _ => null };
  }

  /// Switches for this run only; [choose] also remembers it.
  void use(Locale? locale) {
    _chosen = locale;
    notifyListeners();
  }

  Future<void> choose(Locale locale) async {
    use(locale);
    await (await SharedPreferences.getInstance()).setString(_key, locale.languageCode);
  }
}

AppLocalizations _texts = lookupAppLocalizations(AppLanguage.instance.locale);

/// The app's text in the current language. A global rather than a lookup through the widget tree,
/// because controllers and notifications need it where there is no BuildContext.
AppLocalizations get tr {
  final locale = AppLanguage.instance.locale;
  return _texts.localeName == locale.languageCode ? _texts : _texts = lookupAppLocalizations(locale);
}
