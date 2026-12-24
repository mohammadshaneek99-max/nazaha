import 'dart:convert';

import 'package:http/http.dart' as http;

import '../config.dart';

/// Server error carrying an NZ_* code, or a network failure.
class ApiError implements Exception {
  final String code;
  final String? detail;
  final bool network;
  ApiError(this.code, {this.detail, this.network = false});

  bool get isAuth => code == 'NZ_AUTH' || code == 'NZ_DEVICE_REVOKED';

  String get message => errorText(code, detail);

  @override
  String toString() => 'ApiError($code)';
}

String errorText(String code, [String? detail]) {
  switch (code) {
    case 'NZ_BAD_LOGIN':
      return 'الرقم الجامعي أو كلمة المرور غير صحيحة. تأكد منهما وحاول من جديد';
    case 'NZ_NEEDS_ACTIVATION':
      return 'حسابك غير مفعّل بعد. فعّله أولاً برمز التفعيل من جامعتك';
    case 'NZ_BAD_ACTIVATION':
      return 'الرقم الجامعي أو رمز التفعيل غير صحيح. تأكد منهما أو اطلب رمزاً جديداً من جامعتك';
    case 'NZ_WEAK_PASSWORD':
      return 'كلمة المرور يجب أن تكون 8 أحرف على الأقل';
    case 'NZ_RATE':
      return 'محاولات كثيرة. انتظر 15 دقيقة ثم حاول من جديد';
    case 'NZ_AUTH':
      return 'انتهت الجلسة، سجّل الدخول من جديد';
    case 'NZ_DEVICE_REVOKED':
      return 'تم تسجيل الدخول من جهاز آخر';
    case 'NZ_FORBIDDEN':
      return 'لا تملك صلاحية لهذا الإجراء';
    case 'NZ_IN_EXAM':
      return 'لا يمكن تنفيذ هذا أثناء امتحان جارٍ';
    case 'NZ_BAD_QR':
      return 'الرمز غير صالح أو منتهي. اطلب من الطالب تحديث الشاشة';
    case 'NZ_BAD_CODE':
      return 'الرمز اليدوي غير صحيح';
    case 'NZ_IN_OTHER_SESSION':
      return 'الطالب مسجّل في جلسة أخرى${detail != null ? ': $detail' : ''}';
    case 'NZ_SESSION_ENDED':
      return 'انتهت هذه الجلسة';
    case 'NZ_ALREADY_STARTED':
      return 'الامتحان بدأ مسبقاً';
    case 'NZ_NO_STUDENTS':
      return 'امسح طالباً واحداً على الأقل قبل البدء';
    case 'NZ_NOT_FOUND':
      return 'غير موجود';
    case 'NZ_NOT_ENROLLED':
      return 'حسابك غير مسجّل في نزاهة. راجع الدعم الفني في جامعتك';
    case 'NZ_APPEAL_EXISTS':
      return 'قدّمت اعتراض على هذا الامتحان من قبل';
    case 'NZ_APPEAL_CLOSED':
      return 'انتهت مدة الاعتراض (14 يوم من الامتحان)';
    case 'NZ_NO_VIOLATION':
      return 'ما في مخالفة مسجّلة عليك بهذا الامتحان';
    case 'NZ_EXAM_NOT_ENDED':
      return 'بتقدر تعترض بعد ما يخلص الامتحان';
    case 'NZ_CODE_TAKEN':
      return 'هذا الرمز مستخدم لجامعة ثانية';
    case 'NZ_EMAIL_TAKEN':
      return 'هذا الإيميل مستخدم لحساب طالب دخل امتحانات';
    case 'NZ_STAFF_NOT_ADDED':
      return 'هذا بريد موظف. اطلب من إدارة جامعتك إضافتك كمراقب من لوحة الجامعة، ثم ادخل بنفس البريد';
    case 'NZ_USE_UNIVERSITY_LOGIN':
      return 'جامعتك تدخل بحساب الجامعة وليس بكلمة مرور نزاهة. ارجع وادخل ببريدك الجامعي';
    case 'NZ_BAD_EMAIL':
      return 'البريد غير صحيح. اكتب بريدك الجامعي كاملاً';
    case 'NZ_MS_TENANT_UNKNOWN':
    case 'NZ_UNIVERSITY_NOT_JOINED':
      return 'هذا الحساب ليس من جامعة مشتركة في نزاهة. ادخل ببريدك الجامعي وليس الشخصي، أو راجع جامعتك';
    case 'NZ_MS_NOT_CONFIGURED':
      return 'الدخول بحساب الجامعة غير مفعّل بعد. جرّب طريقة ثانية للدخول';
    case 'NZ_MS_TOKEN_INVALID':
      return 'تعذّر التحقق من حساب الجامعة. حاول من جديد';
    case 'NZ_LOGIN_FAILED':
      return 'تعذّر إكمال الدخول الآن. حاول بعد قليل';
    case 'NZ_NETWORK':
      return 'لا يوجد اتصال بالإنترنت';
    case 'NZ_OTP_REQUIRED':
    case 'NZ_2FA_REQUIRED':
      return 'حساب المدير محمي بالتحقق بخطوتين. ادخل من لوحة الجامعة';
    case 'NZ_BAD_OTP':
      return 'رمز التحقق غير صحيح';
    case 'NZ_BOT_LIMIT':
      return 'وصلت الحد: 40 بوت بالجلسة';
    case 'NZ_TOO_MANY_SESSIONS':
      return 'عندك جلسات مفتوحة كثير. أنهِ القديمة أول';
    case 'NZ_BAD_DURATION':
      return 'المدة بين 5 و 480 دقيقة';
    case 'NZ_TENANT_TAKEN':
      return 'حساب Microsoft هذا مربوط بجامعة ثانية';
    default:
      return 'حدث خطأ، حاول مرة أخرى';
  }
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

  Future<dynamic> rpc(String fn, [Map<String, dynamic> args = const {}, Duration timeout = const Duration(seconds: 12)]) async {
    final uri = Uri.parse('${AppConfig.supabaseUrl}/rest/v1/rpc/$fn');
    http.Response res;
    try {
      res = await _client.post(uri, headers: _headers, body: jsonEncode(args)).timeout(timeout);
    } catch (_) {
      throw ApiError('NZ_NETWORK', network: true);
    }
    final body = res.body.isEmpty ? null : _tryDecode(res.body);
    if (res.statusCode >= 200 && res.statusCode < 300) {
      // A Wi-Fi sign-in page can answer 200 with HTML.
      if (body == null && res.body.isNotEmpty && res.body.trim() != 'null') throw ApiError('NZ_NETWORK', network: true);
      // Rate-limited functions return {"error": ...} instead of raising, so the failed attempt is still recorded.
      if (body is Map && body['error'] is String && (body['error'] as String).startsWith('NZ_')) {
        throw ApiError(body['error'] as String);
      }
      return body;
    }
    // An overloaded server answers in JSON too; taken as final, queued evidence would be dropped.
    final code = body is Map && body['message'] is String ? body['message'] as String : '';
    if (!code.startsWith('NZ_') && (res.statusCode >= 500 || res.statusCode == 408 || res.statusCode == 429)) {
      throw ApiError('NZ_NETWORK', network: true);
    }
    if (body is Map && body['message'] is String) {
      final msg = body['message'] as String;
      throw ApiError(msg.startsWith('NZ_') ? msg : 'NZ_UNKNOWN',
          detail: body['details'] is String ? body['details'] as String : null);
    }
    throw ApiError('NZ_UNKNOWN');
  }

  Future<Map<String, dynamic>> function(String name, Map<String, dynamic> body) async {
    final uri = Uri.parse('${AppConfig.supabaseUrl}/functions/v1/$name');
    http.Response res;
    try {
      res = await _client
          .post(uri, headers: {..._headers, 'Authorization': 'Bearer ${AppConfig.supabaseKey}'}, body: jsonEncode(body))
          .timeout(const Duration(seconds: 20));
    } catch (_) {
      throw ApiError('NZ_NETWORK', network: true);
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
