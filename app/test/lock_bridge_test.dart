import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:nazaha/core/lock_bridge.dart';

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  final calls = <MethodCall>[];
  Object? Function(MethodCall call) native = (_) => null;

  setUp(() {
    calls.clear();
    TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger.setMockMethodCallHandler(
      const MethodChannel('nazaha/lock'),
      (call) async {
        calls.add(call);
        return native(call);
      },
    );
  });

  test('a platform without the native side answers with defaults that block nothing', () async {
    native = (_) => throw MissingPluginException();
    final bridge = LockBridge.instance;
    expect(await bridge.permissions(), isEmpty);
    expect(await bridge.request('bluetooth'), isFalse);
    expect(await bridge.hasPasscode(), isTrue);
    expect(await bridge.guidedAccessOn(), isTrue);
    expect(await bridge.drainEvents(), isEmpty);
    expect((await bridge.state()).locked, isFalse);
  });

  test('the chime is the native default, so ringing sends only how to ring', () async {
    native = (_) => null;
    await LockBridge.instance.ring(quiet: true);
    expect(calls.single.method, 'ring');
    expect(calls.single.arguments, {'quiet': true, 'network': false});
  });

  test('the app tells the native side which language it is using', () async {
    native = (_) => null;
    await LockBridge.instance.setLanguage('en');
    expect(calls.single.method, 'setLanguage');
    expect(calls.single.arguments, {'code': 'en'});
  });

  test('a lock reported by an older native build counts as enforced', () async {
    native = (_) => {'locked': true, 'endsAtMs': 60000, 'title': 'Physics 101', 'sessionId': 's1'};
    final state = await LockBridge.instance.state();
    expect(state.locked, isTrue);
    expect(state.enforced, isTrue);
    expect(state.screenOn, isTrue);
    expect(state.endsAt, DateTime.fromMillisecondsSinceEpoch(60000));
    expect(state.sessionId, 's1');
  });

  test('a requested lock that the system does not enforce is reported as such', () async {
    native = (_) => {'locked': true, 'enforced': false, 'screenOn': false};
    final state = await LockBridge.instance.state();
    expect(state.locked, isTrue);
    expect(state.enforced, isFalse);
    expect(state.screenOn, isFalse);
  });
}
