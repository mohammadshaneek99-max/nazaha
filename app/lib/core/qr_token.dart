import 'dart:convert';
import 'dart:typed_data';

import 'package:crypto/crypto.dart';

import 'server_clock.dart';

/// يولّد رمز QR المتغير كل 15 ثانية والرمز اليدوي الاحتياطي كل 60 ثانية.
/// يطابق التحقق في nazaha.qr_device و nazaha.manual_code على الخادم.
class QrToken {
  final String deviceId;
  final List<int> _secret;

  QrToken(this.deviceId, String secretHex) : _secret = _hexToBytes(secretHex);

  static const stepSeconds = 15;

  int get _nowSec => ServerClock.now().millisecondsSinceEpoch ~/ 1000;

  int get currentStep => _nowSec ~/ stepSeconds;

  /// الثواني المتبقية قبل تغيّر الرمز.
  int get secondsLeft => stepSeconds - (_nowSec % stepSeconds);

  String qrPayload([int? step]) {
    final s = step ?? currentStep;
    final mac = Hmac(sha256, _secret).convert(utf8.encode('$deviceId.$s'));
    return 'NZ1.$deviceId.$s.${mac.toString().substring(0, 16)}';
  }

  String manualCode() {
    final s = _nowSec ~/ 60;
    final mac = Hmac(sha256, _secret).convert(utf8.encode('$deviceId.m.$s')).bytes;
    final v = ByteData.sublistView(Uint8List.fromList(mac.sublist(0, 4))).getUint32(0, Endian.big);
    return (v % 1000000).toString().padLeft(6, '0');
  }

  static List<int> _hexToBytes(String hex) {
    final out = <int>[];
    for (var i = 0; i + 1 < hex.length; i += 2) {
      out.add(int.parse(hex.substring(i, i + 2), radix: 16));
    }
    return out;
  }
}
