import 'package:flutter_test/flutter_test.dart';
import 'package:http/http.dart' as http;
import 'package:http/testing.dart';
import 'package:nazaha/core/api.dart';

void main() {
  late Future<http.Response> Function() answer;

  setUpAll(() {
    // Api keeps the client it was created with, so the fake has to be in place first.
    http.runWithClient(() => Api.instance, () => MockClient((_) => answer()));
  });

  void serverSays(String body, int status) => answer = () async => http.Response(body, status);

  Future<Object?> call() => Api.instance.rpc('nz_any');

  Matcher fails(String code, {bool network = false, String? detail}) => throwsA(isA<ApiError>()
      .having((e) => e.code, 'code', code)
      .having((e) => e.network, 'network', network)
      .having((e) => e.detail, 'detail', detail));

  test('a result arrives decoded, and a function that returns nothing gives null', () async {
    serverSays('{"ok":true}', 200);
    expect(await call(), {'ok': true});
    serverSays('', 204);
    expect(await call(), isNull);
    serverSays('null', 200);
    expect(await call(), isNull);
  });

  test('a Wi-Fi sign-in page answering 200 with HTML counts as no connection', () async {
    serverSays('<html>Sign in</html>', 200);
    await expectLater(call(), fails('NZ_NETWORK', network: true));
  });

  test('a request that cannot be sent counts as no connection', () async {
    answer = () => throw http.ClientException('unreachable');
    await expectLater(call(), fails('NZ_NETWORK', network: true));
  });

  test('an error returned instead of raised is still thrown', () async {
    serverSays('{"error":"NZ_RATE"}', 200);
    await expectLater(call(), fails('NZ_RATE'));
  });

  test('a raised error keeps its code and detail', () async {
    serverSays('{"message":"NZ_IN_OTHER_SESSION","details":"Physics 101"}', 400);
    await expectLater(call(), fails('NZ_IN_OTHER_SESSION', detail: 'Physics 101'));
  });

  test('an overloaded server is a connection failure, so queued events are kept', () async {
    for (final status in [500, 503, 408, 429]) {
      serverSays('{"message":"upstream timeout"}', status);
      await expectLater(call(), fails('NZ_NETWORK', network: true), reason: '$status');
    }
  });

  test('a refusal with an NZ code is final whatever the status', () async {
    serverSays('{"message":"NZ_AUTH"}', 500);
    await expectLater(call(), fails('NZ_AUTH'));
  });

  test('any other refusal is an unknown error', () async {
    serverSays('{"message":"permission denied for function"}', 403);
    await expectLater(call(), fails('NZ_UNKNOWN'));
    serverSays('', 404);
    await expectLater(call(), fails('NZ_UNKNOWN'));
  });

  test('an edge function answers with its body or its error code', () async {
    serverSays('{"token":"t"}', 200);
    expect(await Api.instance.function('f', const {}), {'token': 't'});
    serverSays('{"error":"NZ_MS_TOKEN_INVALID"}', 401);
    await expectLater(Api.instance.function('f', const {}), fails('NZ_MS_TOKEN_INVALID'));
    serverSays('Bad gateway', 502);
    await expectLater(Api.instance.function('f', const {}), fails('NZ_UNKNOWN'));
  });

  test('every code the app handles has its own message, and unknown ones share the general one', () {
    final general = errorText('NZ_SOMETHING_NEW');
    for (final code in ['NZ_BAD_LOGIN', 'NZ_AUTH', 'NZ_DEVICE_REVOKED', 'NZ_NETWORK', 'NZ_BAD_QR', 'NZ_TENANT_TAKEN']) {
      expect(errorText(code), isNot(general), reason: code);
    }
    expect(errorText('NZ_OTP_REQUIRED'), errorText('NZ_2FA_REQUIRED'));
    expect(errorText('NZ_IN_OTHER_SESSION', 'Physics 101'), endsWith(': Physics 101'));
    expect(errorText('NZ_IN_OTHER_SESSION'), isNot(contains(':')));
    expect(ApiError('NZ_RATE').message, errorText('NZ_RATE'));
  });
}
