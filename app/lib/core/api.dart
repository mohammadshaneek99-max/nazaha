import 'dart:convert';

import 'package:http/http.dart' as http;

import '../config.dart';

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

const _generalError = 'حدث خطأ، حاول مرة أخرى';
const _adminSignIn = 'حساب المدير محمي بالتحقق بخطوتين. ادخل من لوحة الجامعة';

const _errorTexts = <String, String>{
  'NZ_BAD_LOGIN': 'الرقم الجامعي أو كلمة المرور غير صحيحة. تأكد منهما وحاول من جديد',
  'NZ_NEEDS_ACTIVATION': 'حسابك غير مفعّل بعد. فعّله أولاً برمز التفعيل من جامعتك',
  'NZ_BAD_ACTIVATION': 'الرقم الجامعي أو رمز التفعيل غير صحيح. تأكد منهما أو اطلب رمزاً جديداً من جامعتك',
  'NZ_WEAK_PASSWORD': 'كلمة المرور يجب أن تكون 8 أحرف على الأقل',
  'NZ_RATE': 'محاولات كثيرة. انتظر 15 دقيقة ثم حاول من جديد',
  'NZ_AUTH': 'انتهت الجلسة، سجّل الدخول من جديد',
  'NZ_DEVICE_REVOKED': 'تم تسجيل الدخول من جهاز آخر',
  'NZ_FORBIDDEN': 'لا تملك صلاحية لهذا الإجراء',
  'NZ_IN_EXAM': 'لا يمكن تنفيذ هذا أثناء امتحان جارٍ',
  'NZ_BAD_QR': 'الرمز غير صالح أو منتهي. اطلب من الطالب تحديث الشاشة',
  'NZ_BAD_CODE': 'الرمز اليدوي غير صحيح',
  'NZ_IN_OTHER_SESSION': 'الطالب مسجّل في جلسة أخرى',
  'NZ_SESSION_ENDED': 'انتهت هذه الجلسة',
  'NZ_ALREADY_STARTED': 'الامتحان بدأ مسبقاً',
  'NZ_NO_STUDENTS': 'امسح طالباً واحداً على الأقل قبل البدء',
  'NZ_NOT_FOUND': 'غير موجود',
  'NZ_NOT_ENROLLED': 'حسابك غير مسجّل في نزاهة. راجع الدعم الفني في جامعتك',
  'NZ_APPEAL_EXISTS': 'قدّمت اعتراض على هذا الامتحان من قبل',
  'NZ_APPEAL_CLOSED': 'انتهت مدة الاعتراض (14 يوم من الامتحان)',
  'NZ_NO_VIOLATION': 'ما في مخالفة مسجّلة عليك بهذا الامتحان',
  'NZ_EXAM_NOT_ENDED': 'بتقدر تعترض بعد ما يخلص الامتحان',
  'NZ_CODE_TAKEN': 'هذا الرمز مستخدم لجامعة ثانية',
  'NZ_EMAIL_TAKEN': 'هذا الإيميل مستخدم لحساب طالب دخل امتحانات',
  'NZ_STAFF_NOT_ADDED': 'هذا بريد موظف. اطلب من إدارة جامعتك إضافتك كمراقب من لوحة الجامعة، ثم ادخل بنفس البريد',
  'NZ_USE_UNIVERSITY_LOGIN': 'جامعتك تدخل بحساب الجامعة وليس بكلمة مرور نزاهة. ارجع وادخل ببريدك الجامعي',
  'NZ_BAD_EMAIL': 'البريد غير صحيح. اكتب بريدك الجامعي كاملاً',
  'NZ_MS_TENANT_UNKNOWN': 'هذا الحساب ليس من جامعة مشتركة في نزاهة. ادخل ببريدك الجامعي وليس الشخصي، أو راجع جامعتك',
  'NZ_MS_NOT_CONFIGURED': 'الدخول بحساب الجامعة غير مفعّل بعد. جرّب طريقة ثانية للدخول',
  'NZ_MS_TOKEN_INVALID': 'تعذّر التحقق من حساب الجامعة. حاول من جديد',
  'NZ_NETWORK': 'لا يوجد اتصال بالإنترنت',
  'NZ_OTP_REQUIRED': _adminSignIn,
  'NZ_2FA_REQUIRED': _adminSignIn,
  'NZ_BAD_OTP': 'رمز التحقق غير صحيح',
  'NZ_BOT_LIMIT': 'وصلت الحد: 40 بوت بالجلسة',
  'NZ_TOO_MANY_SESSIONS': 'عندك جلسات مفتوحة كثير. أنهِ القديمة أول',
  'NZ_BAD_DURATION': 'المدة بين 5 و 480 دقيقة',
  'NZ_TENANT_TAKEN': 'حساب Microsoft هذا مربوط بجامعة ثانية',
  'NZ_UNIVERSITY_NOT_JOINED': 'هذا الحساب ليس من جامعة مشتركة في نزاهة. ادخل ببريدك الجامعي وليس الشخصي، أو راجع جامعتك',
  'NZ_LOGIN_FAILED': 'تعذّر إكمال الدخول الآن. حاول بعد قليل',
};

/// The message for an NZ_* code. [detail] names the other session when a student is already in one.
String errorText(String code, [String? detail]) {
  final text = _errorTexts[code] ?? _generalError;
  return code == 'NZ_IN_OTHER_SESSION' && detail != null ? '$text: $detail' : text;
}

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
