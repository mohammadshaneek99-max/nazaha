import 'package:flutter/material.dart';

/// Text colours for the student's screens. The brand green, red and amber are too faint for small
/// text inside a tinted pill, and the amber made for white pages is unreadable on the dark exam screen.
abstract final class StudentInk {
  static const green = Color(0xFF0C6F34);
  static const red = Color(0xFFB42318);
  static const amber = Color(0xFF9A3D07);
  static const amberOnDark = Color(0xFFF5A524);
}

/// A clock time as students say it: `1:48 م`.
String clockTime(DateTime t) {
  final hour = t.hour % 12 == 0 ? 12 : t.hour % 12;
  return '$hour:${t.minute.toString().padLeft(2, '0')} ${t.hour < 12 ? 'ص' : 'م'}';
}

/// A count of minutes with the noun in the form Arabic needs for that number.
String minutesLabel(int minutes) {
  if (minutes <= 0) return 'أقل من دقيقة';
  if (minutes == 1) return 'دقيقة واحدة';
  if (minutes == 2) return 'دقيقتان';
  final tail = minutes % 100;
  return tail >= 3 && tail <= 10 ? '$minutes دقائق' : '$minutes دقيقة';
}

/// What the record holds against the student, in his words rather than the proctor's.
/// [status] is what the proctor's list showed when the violation was recorded.
String recordedReason(String? status) => switch (status) {
      'screen_opened' => 'فُتح قفل الجوال أثناء الامتحان',
      'exit_attempt' => 'خرج الجوال من نزاهة أثناء الامتحان',
      'not_locked' => 'الجوال لم يكن في وضع الامتحان',
      'unlocked_boot' => 'أُعيد تشغيل الجوال خارج وضع الامتحان',
      'unexpected_shutdown' => 'انطفأ الجوال دون طلب',
      'offline' => 'انقطع اتصال الجوال',
      'device_detected' => 'إشارة جهاز قريب منك',
      'unseen' || 'asleep_check' => 'لم يظهر الجوال قرب المراقب',
      'phone_moved' => 'تحرّك الجوال من مكانه',
      'camera_opened' => 'اشتغلت الكاميرا',
      'screen_lit' => 'بقيت الشاشة مضاءة',
      'call_connected' => 'مكالمة أثناء الامتحان',
      'monitor_gap' => 'انقطعت المراقبة لبعض الوقت',
      'app_covered' => 'شيء غطّى نزاهة على الشاشة',
      // No alert from the phone: the proctor recorded what he saw in the hall.
      _ => 'سجّلها المراقب من القاعة، دون تنبيه من الجوال',
    };
