import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:nazaha/core/api.dart';
import 'package:nazaha/core/push.dart';
import 'package:nazaha/core/session_store.dart';
import 'package:nazaha/l10n/l10n.dart';

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  const channel = MethodChannel('nazaha/lock');
  final rpcs = <(String, Map<String, dynamic>)>[];
  Object? Function(MethodCall call) native = (_) => null;
  Future<dynamic> Function(String fn) server = (_) async => null;

  Push push() => Push(rpc: (fn, args) {
        rpcs.add((fn, args));
        return server(fn);
      });

  void signIn(String token) => SessionStore.instance.current = SessionData(
        token: token,
        deviceId: 'd1',
        qrSecret: 's',
        account: Account(id: 'a1', role: 'proctor', fullName: 'Proctor', institutionCode: 'hu', institutionName: 'HU'),
      );

  setUp(() {
    rpcs.clear();
    server = (_) async => null;
    native = (call) => call.method == 'pushToken' ? {'token': 'ab' * 32, 'env': 'production'} : null;
    TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger
        .setMockMethodCallHandler(channel, (call) async => native(call));
    AppLanguage.instance.use(AppLanguage.arabic);
    signIn('t1');
  });

  tearDown(() => SessionStore.instance.current = null);

  test('the alert identifier is the one the database computes', () {
    // select nazaha.push_alert_id('0b6f6a34-52f8-4b61-9d0f-2f6f0c8f3a11', '7c9e6679-7425-40de-944b-e07fc1f90ae7')
    expect(
      Push.alertId('0b6f6a34-52f8-4b61-9d0f-2f6f0c8f3a11', '7c9e6679-7425-40de-944b-e07fc1f90ae7'),
      '7852123cb93eb3937ab2928a836d8186',
    );
  });

  test('the phone is registered once, and again when the language or the sign-in changes', () async {
    final p = push();
    await p.register();
    await p.register();
    expect(rpcs, hasLength(1));
    expect(rpcs.single.$1, 'nz_push_register');
    expect(rpcs.single.$2, {
      'p_token': 't1', 'p_push_token': 'ab' * 32, 'p_platform': 'ios', 'p_env': 'production', 'p_lang': 'ar',
    });

    AppLanguage.instance.use(AppLanguage.english);
    await p.register();
    expect(rpcs.last.$2['p_lang'], 'en');
    signIn('t2');
    await p.register();
    expect(rpcs, hasLength(3));
    expect(rpcs.last.$2['p_token'], 't2');
  });

  test('a phone without a push address registers nothing: Android, or no answer from Apple', () async {
    native = (_) => throw MissingPluginException();
    await push().register();
    native = (_) => null;
    await push().register();
    expect(rpcs, isEmpty);
  });

  test('a failed registration is tried again on the next session', () async {
    final p = push();
    server = (_) async => throw ApiError('NZ_NETWORK', network: true);
    await p.register();
    server = (_) async => null;
    await p.register();
    expect(rpcs, hasLength(2));
  });

  test('the server is told what the app showed only from a registered phone', () async {
    final at = DateTime.utc(2026, 12, 27, 8, 15, 3);
    final p = push();
    await p.seen(at);
    expect(rpcs, isEmpty);
    await p.register();
    await p.seen(at);
    expect(rpcs.last.$1, 'nz_push_seen');
    expect(rpcs.last.$2, {'p_token': 't1', 'p_at': '2026-12-27T08:15:03.000Z'});
  });

  test('signing out unregisters, offline included, and the next sign-in registers again', () async {
    final p = push();
    await p.register();
    server = (_) async => throw ApiError('NZ_NETWORK', network: true);
    await p.unregister();
    expect(rpcs.last.$1, 'nz_push_unregister');
    expect(rpcs.last.$2, {'p_token': 't1'});
    server = (_) async => null;
    await p.register();
    expect(rpcs.last.$1, 'nz_push_register');
  });

  test('a tapped notification hands its session over once', () async {
    String? pending = 's-1';
    native = (call) {
      if (call.method != 'takePushSession') return null;
      final session = pending;
      pending = null;
      return session;
    };
    final p = push()..listen();
    await pumpEventQueue();
    expect(p.opened.value, 's-1');

    p.opened.value = null;
    pending = 's-2';
    await TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger.handlePlatformMessage(
        channel.name, channel.codec.encodeMethodCall(const MethodCall('pushOpened')), (_) {});
    await pumpEventQueue();
    expect(p.opened.value, 's-2');
  });
}
