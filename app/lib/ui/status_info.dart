import 'package:flutter/material.dart';

import 'theme.dart';

/// Label and colour for each value returned by `nazaha.student_status`.
/// Red rings the proctor's alarm, amber asks for a check in person, grey needs no action.
class StatusInfo {
  final String label;
  final Color color;
  final bool red;

  const StatusInfo(this.label, this.color, {this.red = false});

  static StatusInfo of(String status) => _byStatus[status] ?? StatusInfo(status, Nz.muted);

  static const Map<String, StatusInfo> _byStatus = {
    'ready': StatusInfo('تم المسح', Nz.green),
    'asleep': StatusInfo('الشاشة مطفأة', Nz.green),
    'locked': StatusInfo('شاشته مضاءة — خلّه يطفئها', Nz.amber),
    // iOS cannot tell a sleeping screen from a powered-off phone.
    'asleep_check': StatusInfo('جواله ساكت من فترة — مرّ عليه', Nz.amber),
    // Reports itself locked, but the proctor's phone has not heard its beacon.
    'unseen': StatusInfo('جواله مش ظاهر بالقاعة — تأكد أنه على طاولته', Nz.amber),
    // Signs of use without unlocking: a reason to look, not proof.
    'phone_moved': StatusInfo('جواله تحرّك — مرّ عليه', Nz.amber),
    'camera_opened': StatusInfo('الكاميرا اشتغلت — مرّ عليه', Nz.amber),
    'screen_lit': StatusInfo('شاشته مضاءة من فترة — مرّ عليه', Nz.amber),
    'call_connected': StatusInfo('مكالمة على جواله — مرّ عليه', Nz.amber),
    'monitor_gap': StatusInfo('جواله توقف عن الإرسال قليلاً — مرّ عليه', Nz.amber),
    'app_covered': StatusInfo('شيء ظهر فوق نزاهة (إشعار أو مكالمة) — مرّ عليه', Nz.amber),
    'power_requested': StatusInfo('يطلب إطفاء جواله', Nz.amber),
    'violation': StatusInfo('مخالفة مسجّلة', Nz.red, red: true),
    'screen_opened': StatusInfo('فتح جواله', Nz.red, red: true),
    'exit_attempt': StatusInfo('طلع من نزاهة', Nz.red, red: true),
    'not_locked': StatusInfo('جواله ليس بوضع الامتحان', Nz.red, red: true),
    // Still needs the proctor, but it is the network's fault more often than the student's.
    'offline': StatusInfo('انقطع اتصال جواله — مشكلة إنترنت', Nz.blue, red: true),
    'unlocked_boot': StatusInfo('أعاد تشغيل جواله خارج وضع الامتحان', Nz.red, red: true),
    'device_detected': StatusInfo('معه جهاز ثاني', Nz.red, red: true),
    'unexpected_shutdown': StatusInfo('أطفأ جواله بدون إذن', Nz.red, red: true),
    'powered_off': StatusInfo('معذور', Nz.muted),
    'battery_dead': StatusInfo('بطاريته فضيت', Nz.muted),
    'no_device': StatusInfo('بدون جوال', Nz.muted),
    'finished': StatusInfo('طلع من الامتحان', Nz.muted),
  };
}
