import 'dart:convert';

import 'package:flutter_secure_storage/flutter_secure_storage.dart';

class Account {
  final String id;
  final String role; // student | proctor | admin | dean
  final String fullName;
  final String? number;
  final String? faculty;
  final String? email;
  final String institutionCode;
  final String institutionName;

  Account({
    required this.id,
    required this.role,
    required this.fullName,
    required this.institutionCode,
    required this.institutionName,
    this.number,
    this.faculty,
    this.email,
  });

  bool get isStudent => role == 'student';

  factory Account.fromLogin(Map<String, dynamic> j) {
    final a = j['account'] as Map<String, dynamic>;
    final i = j['institution'] as Map<String, dynamic>;
    return Account(
      id: a['id'] as String,
      role: a['role'] as String,
      fullName: a['full_name'] as String,
      number: a['university_number'] as String?,
      faculty: a['faculty'] as String?,
      email: a['email'] as String?,
      institutionCode: i['code'] as String,
      institutionName: i['name'] as String,
    );
  }

  Map<String, dynamic> toJson() => {
        'id': id,
        'role': role,
        'full_name': fullName,
        'number': number,
        'faculty': faculty,
        'email': email,
        'inst_code': institutionCode,
        'inst_name': institutionName,
      };

  factory Account.fromJson(Map<String, dynamic> j) => Account(
        id: j['id'] as String,
        role: j['role'] as String,
        fullName: j['full_name'] as String,
        number: j['number'] as String?,
        faculty: j['faculty'] as String?,
        email: j['email'] as String?,
        institutionCode: j['inst_code'] as String,
        institutionName: j['inst_name'] as String,
      );
}

class SessionData {
  final String token;
  final String deviceId;
  final String qrSecret;
  final Account account;
  SessionData({required this.token, required this.deviceId, required this.qrSecret, required this.account});
}

/// The signed-in account and its credentials, kept in the platform keystore.
class SessionStore {
  SessionStore._();
  static final SessionStore instance = SessionStore._();

  static const _storage = FlutterSecureStorage(
    aOptions: AndroidOptions(encryptedSharedPreferences: true),
    iOptions: IOSOptions(accessibility: KeychainAccessibility.first_unlock_this_device),
  );

  SessionData? current;

  Future<SessionData?> load() async {
    try {
      final token = await _storage.read(key: 'nz_token');
      final dev = await _storage.read(key: 'nz_device');
      final sec = await _storage.read(key: 'nz_secret');
      final acc = await _storage.read(key: 'nz_account');
      if (token == null || dev == null || sec == null || acc == null) return null;
      current = SessionData(
        token: token,
        deviceId: dev,
        qrSecret: sec,
        account: Account.fromJson(jsonDecode(acc) as Map<String, dynamic>),
      );
      return current;
    } catch (_) {
      return null;
    }
  }

  Future<SessionData> saveLogin(Map<String, dynamic> j) async {
    final s = SessionData(
      token: j['token'] as String,
      deviceId: (j['device'] as Map)['id'] as String,
      qrSecret: (j['device'] as Map)['qr_secret'] as String,
      account: Account.fromLogin(j),
    );
    await _storage.write(key: 'nz_token', value: s.token);
    await _storage.write(key: 'nz_device', value: s.deviceId);
    await _storage.write(key: 'nz_secret', value: s.qrSecret);
    await _storage.write(key: 'nz_account', value: jsonEncode(s.account.toJson()));
    if (j['owner_token'] is String) await _storage.write(key: 'nz_owner_token', value: j['owner_token'] as String);
    current = s;
    return s;
  }

  /// Issued alongside a Microsoft sign-in when the account is a platform owner.
  Future<String?> get ownerToken => _storage.read(key: 'nz_owner_token');
  Future<void> clearOwner() => _storage.delete(key: 'nz_owner_token');

  Future<void> clear() async {
    for (final k in ['nz_token', 'nz_device', 'nz_secret', 'nz_account', 'nz_owner_token']) {
      await _storage.delete(key: k);
    }
    // Last: the screen being left still reads it.
    current = null;
  }

  // Raise the version in the key to ask every phone again.
  Future<bool> get permissionsDone async => (await _storage.read(key: 'nz_perms_done_v3')) == '1';
  Future<void> setPermissionsDone() => _storage.write(key: 'nz_perms_done_v3', value: '1');

  /// The proctor's choice to be alerted by vibration only, so the hall stays quiet.
  bool quietAlerts = false;
  Future<void> loadQuietAlerts() async => quietAlerts = (await _storage.read(key: 'nz_quiet_alerts')) == '1';
  Future<void> setQuietAlerts(bool v) {
    quietAlerts = v;
    return _storage.write(key: 'nz_quiet_alerts', value: v ? '1' : '0');
  }
}
