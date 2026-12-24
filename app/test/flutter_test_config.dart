import 'dart:async';

import 'package:nazaha/l10n/l10n.dart';

/// Tests assert the Arabic text unless they switch language themselves.
Future<void> testExecutable(FutureOr<void> Function() testMain) async {
  AppLanguage.instance.use(AppLanguage.arabic);
  await testMain();
}
