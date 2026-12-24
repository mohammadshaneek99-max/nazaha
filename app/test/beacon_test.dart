import 'package:flutter_test/flutter_test.dart';
import 'package:nazaha/core/ble.dart';
import 'package:nazaha/core/uuid.dart';

void main() {
  test('sixteen bytes are written as 8-4-4-4-12, and a shorter list is padded with zeros', () {
    expect(uuidText(List.generate(16, (i) => i)), '00010203-0405-0607-0809-0a0b0c0d0e0f');
    expect(uuidText([0xAB, 0x01]), 'ab010000-0000-0000-0000-000000000000');
  });

  // The same layout is written by NazahaBeacon.kt and read by AppDelegate.swift.
  test('a student beacon carries the session code, the student number, battery and flags', () {
    expect(
      NzBeacon.studentUuid(code: 0x3A4D, bleId: 0x0102, battery: 87, flags: 3),
      '4e5a013a-4d01-0257-0300-000000000000',
    );
    expect(NzBeacon.studentUuid(code: 1, bleId: 1, battery: 250, flags: 0), startsWith('4e5a0100-0100-0164-00'));
  });

  test('a proctor beacon carries the session code, the state and the end time in seconds', () {
    final endsAt = DateTime.fromMillisecondsSinceEpoch(0x65920080 * 1000);
    expect(NzBeacon.proctorUuid(code: 0x3A4D, status: 2, endsAt: endsAt), '4e5a023a-4d02-6592-0080-000000000000');
    expect(NzBeacon.proctorUuid(code: 0x3A4D, status: 1), '4e5a023a-4d01-0000-0000-000000000000');
  });
}
