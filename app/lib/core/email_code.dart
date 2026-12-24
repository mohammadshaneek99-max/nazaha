import 'api.dart';
import 'device_meta.dart';

/// Sign-in with a six-digit code mailed to the university address, for universities that use
/// neither Microsoft nor Google. The server sets the limits; the numbers here only pace the screen.
class EmailCode {
  static const length = 6;
  static const resendAfter = Duration(seconds: 60);
  static const validMinutes = 10;

  /// The digits of what was typed or pasted; mail apps add spaces and dashes when a code is copied.
  static String digits(String typed) => typed.replaceAll(RegExp('[^0-9]'), '');

  static bool isComplete(String typed) => digits(typed).length == length;

  static String resendLabel(int secondsLeft) =>
      secondsLeft > 0 ? 'رمز جديد بعد $secondsLeft ثانية' : 'أرسل رمزاً جديداً';

  /// The reply is the same whether or not the address has an account.
  static Future<void> request(String email) async {
    await Api.instance.function('nz-email-code', {'email': email});
  }

  /// The signed-in session, in the shape every other sign-in returns.
  static Future<Map<String, dynamic>> verify(String email, String code) async {
    final res = await Api.instance.rpc('nz_email_code_verify', {
      'p_email': email,
      'p_code': code,
      'p_device': await deviceMeta(),
    });
    return Map<String, dynamic>.from(res as Map);
  }

  static String errorText(Object error) {
    if (error is! ApiError) return ApiError('NZ_UNKNOWN').message;
    switch (error.code) {
      case 'NZ_BAD_EMAIL_CODE':
        return 'الرمز غير صحيح أو انتهت مدته. تأكد منه أو اطلب رمزاً جديداً';
      case 'NZ_CODE_WAIT':
        return 'أرسلنا لك رمزاً قبل قليل. تفقّد بريدك، وبعد دقيقة تقدر تطلب غيره';
      case 'NZ_MAIL_LIMIT':
        return 'وصلنا حدّ الرسائل لليوم. جرّب غداً أو راجع الدعم الفني في جامعتك';
      case 'NZ_MAIL_NOT_CONFIGURED':
      case 'NZ_LOGIN_FAILED':
        return 'تعذّر إرسال الرمز الآن. جرّب بعد قليل';
      default:
        return error.message;
    }
  }
}
