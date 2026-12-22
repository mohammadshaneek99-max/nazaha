import 'package:flutter/material.dart';

import 'theme.dart';

/// Label and colour for each value returned by `nazaha.student_status`.
///
/// Red statuses ring the proctor's alarm; amber ones ask the proctor to check
/// in person; grey ones need no action.
class StatusInfo {
  final String label;
  final Color color;
  final bool red;

  const StatusInfo(this.label, this.color, {this.red = false});

  static StatusInfo of(String status) => _byStatus[status] ?? StatusInfo(status, Nz.gray);

  static const Map<String, StatusInfo> _byStatus = {
    'ready': StatusInfo('تم المسح', Nz.green),
    'asleep': StatusInfo('الشاشة مطفأة', Nz.green),
    'locked': StatusInfo('الشاشة شغّالة — خلّيه يطفيها', Nz.amber),
    // iOS cannot tell a sleeping screen from a powered-off phone.
    'asleep_check': StatusInfo('الشاشة مطفأة — تحقّق منه', Nz.amber),
    // Reports itself locked, but the proctor's phone has not heard its beacon.
    'unseen': StatusInfo('جهازه ما ظهر قريب — تحقّق منه', Nz.amber),
    // Signs of use without unlocking. The proctor looks; nobody is accused.
    'phone_moved': StatusInfo('رفع جواله عن الطاولة — شيّك عليه', Nz.amber),
    'camera_opened': StatusInfo('الكاميرا اشتغلت — شيّك عليه', Nz.amber),
    'screen_lit': StatusInfo('الشاشة ضايلة مضوّية — شيّك عليه', Nz.amber),
    'call_connected': StatusInfo('في مكالمة — شيّك عليه', Nz.amber),
    'monitor_gap': StatusInfo('المراقبة انقطعت شوي — شيّك عليه', Nz.amber),
    'app_covered': StatusInfo('في إشي غطّى نزاهة — شيّك عليه', Nz.amber),
    'power_requested': StatusInfo('يطلب إطفاء الجهاز', Nz.amber),
    'violation': StatusInfo('مخالفة مسجّلة', Nz.red, red: true),
    'screen_opened': StatusInfo('فتح جواله', Nz.red, red: true),
    'exit_attempt': StatusInfo('طلع من التطبيق', Nz.red, red: true),
    'not_locked': StatusInfo('خارج نزاهة', Nz.red, red: true),
    'offline': StatusInfo('انقطع الاتصال', Nz.red, red: true),
    'unlocked_boot': StatusInfo('اشتغل الجهاز بدون حجز', Nz.red, red: true),
    'device_detected': StatusInfo('تم رصد جهاز', Nz.red, red: true),
    'unexpected_shutdown': StatusInfo('أُطفئ بدون إذن', Nz.red, red: true),
    'powered_off': StatusInfo('مطفأ بإذن', Nz.gray),
    'battery_dead': StatusInfo('نفدت البطارية', Nz.gray),
    'no_device': StatusInfo('بلا جهاز', Nz.gray),
    'finished': StatusInfo('انتهى', Nz.gray),
  };
}
