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
    'locked': StatusInfo('الشاشة شغّالة — خلّيه يطفيها', Nz.amber),
    // iOS cannot tell a sleeping screen from a powered-off phone.
    'asleep_check': StatusInfo('الشاشة مطفأة — تحقّق منه', Nz.amber),
    // Reports itself locked, but the proctor's phone has not heard its beacon.
    'unseen': StatusInfo('جهازه ما ظهر قريب — تحقّق منه', Nz.amber),
    // Signs of use without unlocking: a reason to look, not proof.
    'phone_moved': StatusInfo('جواله تحرّك — شيّك عليه', Nz.amber),
    'camera_opened': StatusInfo('الكاميرا اشتغلت — شيّك عليه', Nz.amber),
    'screen_lit': StatusInfo('الشاشة ضايلة مضوّية — شيّك عليه', Nz.amber),
    'call_connected': StatusInfo('في مكالمة — شيّك عليه', Nz.amber),
    'monitor_gap': StatusInfo('المراقبة انقطعت شوي — شيّك عليه', Nz.amber),
    'app_covered': StatusInfo('في إشي غطّى نزاهة — شيّك عليه', Nz.amber),
    'power_requested': StatusInfo('يطلب إطفاء الجهاز', Nz.amber),
    'violation': StatusInfo('مخالفة مسجّلة', Nz.red, red: true),
    'screen_opened': StatusInfo('انفتح قفل جواله', Nz.red, red: true),
    'exit_attempt': StatusInfo('جواله طلع من نزاهة', Nz.red, red: true),
    'not_locked': StatusInfo('خارج نزاهة', Nz.red, red: true),
    // Still needs the proctor, but it is the network's fault more often than the student's.
    'offline': StatusInfo('انقطع اتصاله — مشكلة نت', Nz.blue, red: true),
    'unlocked_boot': StatusInfo('جواله اشتغل من جديد برّا وضع الامتحان', Nz.red, red: true),
    'device_detected': StatusInfo('إشارة جهاز قريب منه', Nz.red, red: true),
    'unexpected_shutdown': StatusInfo('جواله انطفى بدون طلب', Nz.red, red: true),
    'powered_off': StatusInfo('مطفأ بإذن', Nz.muted),
    'battery_dead': StatusInfo('نفدت البطارية', Nz.muted),
    'no_device': StatusInfo('بلا جهاز', Nz.muted),
    'finished': StatusInfo('انتهى', Nz.muted),
  };
}
