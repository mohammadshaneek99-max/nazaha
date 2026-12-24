import 'dart:convert';

import 'package:flutter_secure_storage/flutter_secure_storage.dart';

class Account {
  final String id;
  final String role; // student, proctor, admin or dean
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

  static const _token = 'nz_token';
  static const _device = 'nz_device';
  static const _qrSecret = 'nz_secret';
  static const _account = 'nz_account';
  static const _ownerToken = 'nz_owner_token';
  // Raise the version to ask every phone for its permissions again.
  static const _permissionsDone = 'nz_perms_done_v3';
  static const _quietAlerts = 'nz_quiet_alerts';

  SessionData? current;

  Future<SessionData?> load() async {
    try {
      final token = await _storage.read(key: _token);
      final dev = await _storage.read(key: _device);
      final sec = await _storage.read(key: _qrSecret);
      final acc = await _storage.read(key: _account);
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
    await _storage.write(key: _token, value: s.token);
    await _storage.write(key: _device, value: s.deviceId);
    await _storage.write(key: _qrSecret, value: s.qrSecret);
    await _storage.write(key: _account, value: jsonEncode(s.account.toJson()));
    if (j['owner_token'] is String) await _storage.write(key: _ownerToken, value: j['owner_token'] as String);
    current = s;
    return s;
  }

  /// Issued alongside a Microsoft sign-in when the account is a platform owner.
  Future<String?> get ownerToken => _storage.read(key: _ownerToken);
  Future<void> clearOwner() => _storage.delete(key: _ownerToken);

  Future<void> clear() async {
    for (final k in [_token, _device, _qrSecret, _account, _ownerToken]) {
      await _storage.delete(key: k);
    }
    // Last: the screen being left still reads it.
    current = null;
  }

  Future<bool> get permissionsDone async => (await _storage.read(key: _permissionsDone)) == '1';
  Future<void> setPermissionsDone() => _storage.write(key: _permissionsDone, value: '1');

  /// The proctor's choice to be alerted by vibration only, so the hall stays quiet.
  bool quietAlerts = false;
  Future<void> loadQuietAlerts() async => quietAlerts = (await _storage.read(key: _quietAlerts)) == '1';
  Future<void> setQuietAlerts(bool v) {
    quietAlerts = v;
    return _storage.write(key: _quietAlerts, value: v ? '1' : '0');
  }
}
