import 'package:flutter/material.dart';

import 'event_queue.dart';
import 'lock_bridge.dart';
import 'session_store.dart';

/// Where a session starts and ends. main.dart registers the screens, so a screen can send the
/// user home or back to sign-in without importing the screens it leads to.
final navKey = GlobalKey<NavigatorState>();

Widget Function() _loginScreen = () => const SizedBox.shrink();
Widget Function(SessionData) _homeScreen = (_) => const SizedBox.shrink();

void registerScreens({required Widget Function() login, required Widget Function(SessionData) home}) {
  _loginScreen = login;
  _homeScreen = home;
}

Future<Widget> homeFor(SessionData s) async => _homeScreen(s);

/// Stores the server's answer to a sign-in and returns the screen it leads to.
/// Native code gets the token first, so it can report from the moment that screen opens.
Future<Widget> startSession(Map<String, dynamic> login) async {
  final s = await SessionStore.instance.saveLogin(login);
  await LockBridge.instance.configure(s.token);
  return _homeScreen(s);
}

/// The server no longer accepts this sign-in. A phone in an exam stays as it is: the hall comes first,
/// and the student screen signs out once the exam is over.
Future<void> leaveExpiredSession() async {
  if (SessionStore.instance.current == null) return;
  if ((await LockBridge.instance.state()).locked) return;
  await signOutToLogin();
}

bool _signingOut = false;

/// Also called when the session expires or the account signs in on another device.
Future<void> signOutToLogin() async {
  if (_signingOut) return;
  _signingOut = true;
  try {
    final account = SessionStore.instance.current?.account.id;
    await LockBridge.instance.stopLock();
    // Native events carry no owner: queue them under this account before the next one signs in.
    if (account != null) await EventQueue.instance.add(account, await LockBridge.instance.drainEvents());
    await LockBridge.instance.clear();
    await SessionStore.instance.clear();
  } finally {
    _signingOut = false;
  }
  navKey.currentState?.pushAndRemoveUntil(
    MaterialPageRoute(builder: (_) => _loginScreen()),
    (_) => false,
  );
}
