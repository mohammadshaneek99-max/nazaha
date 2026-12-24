import 'dart:convert';

import 'package:http/http.dart' as http;

import '../config.dart';
import '../l10n/l10n.dart';

/// Server error carrying an NZ_* code, or a network failure.
class ApiError implements Exception {
  final String code;
  final String? detail;
  final bool network;
  ApiError(this.code, {this.detail, this.network = false});

  /// The request never got a usable answer, so it is worth sending again.
  ApiError.offline() : this('NZ_NETWORK', network: true);

  bool get isAuth => code == 'NZ_AUTH' || code == 'NZ_DEVICE_REVOKED';

  String get message => errorText(code, detail);

  @override
  String toString() => 'ApiError($code)';
}

/// The message for an NZ_* code. [detail] names the other session when a student is already in one.
String errorText(String code, [String? detail]) {
  final text = _knownError(code) ?? tr.errGeneral;
  return code == 'NZ_IN_OTHER_SESSION' && detail != null ? '$text: $detail' : text;
}

String? _knownError(String code) => switch (code) {
      'NZ_BAD_LOGIN' => tr.errBadLogin,
      'NZ_NEEDS_ACTIVATION' => tr.errNeedsActivation,
      'NZ_BAD_ACTIVATION' => tr.errBadActivation,
      'NZ_WEAK_PASSWORD' => tr.errWeakPassword,
      'NZ_RATE' => tr.errRate,
      'NZ_AUTH' => tr.errAuth,
      'NZ_DEVICE_REVOKED' => tr.errDeviceRevoked,
      'NZ_FORBIDDEN' => tr.errForbidden,
      'NZ_IN_EXAM' => tr.errInExam,
      'NZ_BAD_QR' => tr.errBadQr,
      'NZ_BAD_CODE' => tr.errBadCode,
      'NZ_IN_OTHER_SESSION' => tr.errInOtherSession,
      'NZ_SESSION_ENDED' => tr.errSessionEnded,
      'NZ_ALREADY_STARTED' => tr.errAlreadyStarted,
      'NZ_NO_STUDENTS' => tr.errNoStudents,
      'NZ_NOT_FOUND' => tr.errNotFound,
      'NZ_NOT_ENROLLED' => tr.errNotEnrolled,
      'NZ_APPEAL_EXISTS' => tr.errAppealExists,
      'NZ_APPEAL_CLOSED' => tr.errAppealClosed,
      'NZ_NO_VIOLATION' => tr.errNoViolation,
      'NZ_EXAM_NOT_ENDED' => tr.errExamNotEnded,
      'NZ_CODE_TAKEN' => tr.errCodeTaken,
      'NZ_EMAIL_TAKEN' => tr.errEmailTaken,
      'NZ_STAFF_NOT_ADDED' => tr.errStaffNotAdded,
      'NZ_USE_UNIVERSITY_LOGIN' => tr.errUseUniversityLogin,
      'NZ_BAD_EMAIL' => tr.errBadEmail,
      'NZ_MS_TENANT_UNKNOWN' || 'NZ_UNIVERSITY_NOT_JOINED' => tr.errUniversityNotJoined,
      'NZ_MS_NOT_CONFIGURED' => tr.errMsNotConfigured,
      'NZ_MS_TOKEN_INVALID' => tr.errMsTokenInvalid,
      'NZ_NETWORK' => tr.errNetwork,
      'NZ_OTP_REQUIRED' || 'NZ_2FA_REQUIRED' => tr.errAdminSignIn,
      'NZ_BAD_OTP' => tr.errBadOtp,
      'NZ_BOT_LIMIT' => tr.errBotLimit,
      'NZ_TOO_MANY_SESSIONS' => tr.errTooManySessions,
      'NZ_BAD_DURATION' => tr.errBadDuration,
      'NZ_TENANT_TAKEN' => tr.errTenantTaken,
      'NZ_LOGIN_FAILED' => tr.errLoginFailed,
      'NZ_TRY_AGAIN' => tr.errTryAgain,
      'NZ_NUMBER_TAKEN' => tr.errNumberTaken,
      'NZ_BAD_EVENT' || 'NZ_BAD_INPUT' || 'NZ_METHOD' => tr.errBadRequest,
      'NZ_BAD_RANGE' => tr.errBadRange,
      'NZ_DEMO_READONLY' => tr.errDemoReadOnly,
      'NZ_NOT_OWNER' => tr.errNotOwner,
      'NZ_NOT_ADMIN' => tr.errNotAdmin,
      'NZ_2FA_ALREADY' => tr.err2faAlready,
      'NZ_APPEAL_DECIDED' => tr.errAppealDecided,
      'NZ_CANNOT_VOID' => tr.errCannotVoid,
      'NZ_FACULTY_REQUIRED' => tr.errFacultyRequired,
      'NZ_INVOICE_EXISTS' => tr.errInvoiceExists,
      'NZ_NOTHING_TO_BILL' => tr.errNothingToBill,
      'NZ_SELF_LOCKOUT' => tr.errSelfLockout,
      _ => null,
    };

/// Thin client for the public.nz_* RPC surface.
class Api {
  Api._();
  static final Api instance = Api._();

  final http.Client _client = http.Client();

  Map<String, String> get _headers => {
        'apikey': AppConfig.supabaseKey,
        'Content-Type': 'application/json',
        'Accept': 'application/json',
      };

  Future<dynamic> rpc(
    String fn, [
    Map<String, dynamic> args = const {},
    Duration timeout = const Duration(seconds: 12),
  ]) async {
    final uri = Uri.parse('${AppConfig.supabaseUrl}/rest/v1/rpc/$fn');
    http.Response res;
    try {
      res = await _client.post(uri, headers: _headers, body: jsonEncode(args)).timeout(timeout);
    } catch (_) {
      throw ApiError.offline();
    }
    final body = res.body.isEmpty ? null : _tryDecode(res.body);
    if (res.statusCode >= 200 && res.statusCode < 300) {
      // A Wi-Fi sign-in page can answer 200 with HTML.
      if (body == null && res.body.isNotEmpty && res.body.trim() != 'null') throw ApiError.offline();
      // Rate-limited functions return {"error": ...} instead of raising, so the failed attempt is still recorded.
      if (body is Map && body['error'] is String && (body['error'] as String).startsWith('NZ_')) {
        throw ApiError(body['error'] as String);
      }
      return body;
    }
    final message = body is Map && body['message'] is String ? body['message'] as String : null;
    final known = message != null && message.startsWith('NZ_');
    // An overloaded server answers in JSON too; taken as final, queued evidence would be dropped.
    if (!known && (res.statusCode >= 500 || res.statusCode == 408 || res.statusCode == 429)) throw ApiError.offline();
    if (message == null) throw ApiError('NZ_UNKNOWN');
    final details = (body as Map)['details'];
    throw ApiError(known ? message : 'NZ_UNKNOWN', detail: details is String ? details : null);
  }

  Future<Map<String, dynamic>> function(String name, Map<String, dynamic> body) async {
    final uri = Uri.parse('${AppConfig.supabaseUrl}/functions/v1/$name');
    http.Response res;
    try {
      res = await _client
          .post(uri, headers: {..._headers, 'Authorization': 'Bearer ${AppConfig.supabaseKey}'}, body: jsonEncode(body))
          .timeout(const Duration(seconds: 20));
    } catch (_) {
      throw ApiError.offline();
    }
    final data = _tryDecode(res.body);
    if (res.statusCode == 200 && data is Map<String, dynamic>) return data;
    throw ApiError(data is Map && data['error'] is String ? data['error'] as String : 'NZ_UNKNOWN');
  }

  static dynamic _tryDecode(String s) {
    try {
      return jsonDecode(s);
    } catch (_) {
      return null;
    }
  }
}
