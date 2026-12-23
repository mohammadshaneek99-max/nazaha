/// Works out what a nearby device is from what it broadcasts.
/// Numbers come from the Bluetooth SIG lists of company and service identifiers.
abstract final class DeviceKind {
  static const unknown = 'جهاز غير معروف';
  static const _earbuds = 'سماعة أذن';
  static const _hearing = 'سماعة، ممكن طبية';

  static const Map<int, String> _makers = {
    // Headsets and earbuds
    0x009E: 'سماعة Bose',
    0x0057: 'سماعة JBL',
    0x075A: 'سماعة JBL',
    0x0055: 'سماعة Plantronics',
    0x0494: 'سماعة Sennheiser',
    0x0618: 'سماعة Audio-Technica',
    0x065A: 'سماعة Marshall',
    0x07C9: 'سماعة Skullcandy',
    0x07E0: 'سماعة Edifier',
    0x00CC: 'سماعة Beats',
    0x0CC2: 'سماعة Anker',
    0x0103: 'سماعة Bang & Olufsen',
    0x02B0: _earbuds, // Bestechnic: chips inside many low-cost earbuds
    0x012D: 'جهاز Sony',
    0x0CCB: 'جهاز Nothing',
    // Hearing-aid makers: the proctor should ask before treating it as cheating
    0x0067: _hearing, // GN Hearing
    0x00BA: _hearing, // Starkey
    0x0107: _hearing, // Demant (Oticon)
    0x01E0: _hearing, // WS Audiology (Widex, Signia)
    0x0282: _hearing, // Sonova (Phonak)
    // Phones
    0x0075: 'جهاز سامسونج', // phones, earbuds and watches share it
    0x00E0: 'جوال أندرويد',
    0x038F: 'جوال شاومي',
    0x027D: 'جوال هواوي',
    0x09C6: 'جوال Honor',
    0x079A: 'جوال Oppo',
    0x072F: 'جوال OnePlus',
    0x0837: 'جوال Vivo',
    0x08A4: 'جوال Realme',
    0x0942: 'جوال Infinix أو Tecno',
    // Watches and computers
    0x0087: 'ساعة Garmin',
    0x0157: 'ساعة Amazfit',
    0x0171: 'جهاز أمازون',
    0x01AB: 'جهاز Meta (نظارة ذكية أو خوذة)',
    0x02E5: 'قطعة إلكترونية (ESP32)',
  };

  /// Services that name the kind of device, and whether a student should not have it.
  static const Map<int, (String, bool)> _services = {
    0x184E: (_earbuds, true), // LE Audio
    0x1850: (_earbuds, true),
    0x1853: (_earbuds, true),
    0xFE2C: ('سماعة أو ملحق', true), // Google Fast Pair
    0x180D: ('ساعة ذكية', true), // heart rate
    0xFEE0: ('ساعة أو سوار شاومي', true),
    0xFEF3: ('جوال أندرويد', true), // Google Nearby
    0x1812: ('كيبورد أو ماوس', true),
    0xFEED: ('متعقّب Tile', false),
    0xFEEC: ('متعقّب Tile', false),
    0xFD5A: ('متعقّب SmartTag', false),
    0xFEAA: ('بيكون ثابت', false), // Eddystone
    0xFE95: ('جهاز شاومي', false),
  };

  // Models in Apple's pairing broadcast, which AirPods and Beats send with the case open or in the ear.
  static const Map<int, String> _airpods = {
    0x2002: 'AirPods',
    0x200F: 'AirPods 2',
    0x2013: 'AirPods 3',
    0x200E: 'AirPods Pro',
    0x2014: 'AirPods Pro 2',
    0x2024: 'AirPods Pro 2',
    0x200A: 'AirPods Max',
  };

  static final _names = <(RegExp, String, bool)>[
    // Before earbuds: camera glasses also carry audio names.
    (RegExp(r'ray-?ban|meta (view|glass|wayfarer)|oakley|xreal|rokid|echo frames|spectacles|smart ?glass|نظار'), 'نظارة ذكية', true),
    (
      RegExp(r'airpods|buds|earbud|headphone|headset|earphone|سماع|\btws\b|soundcore|jabra|\bbose\b|beats|sennheiser|'
          r'skullcandy|\bqcy\b|haylou|edifier|thinkplus|oraimo|\bw[hf]-'),
      _earbuds,
      true,
    ),
    (RegExp(r'watch|band\b|ساعة|fitbit|amazfit'), 'ساعة ذكية', true),
    (RegExp(r'iphone'), 'آيفون', true),
    (RegExp(r'ipad|\btab\b|tablet|galaxy tab|matepad'), 'تابلت', true),
    (
      RegExp(r'macbook|imac|laptop|notebook|desktop|\bpc\b|thinkpad|surface|vivobook|zenbook|ideapad|inspiron|latitude|'
          r'pavilion|elitebook|galaxy book|legion|\brog\b|predator|aspire|dell|lenovo|\bhp\b|asus|\bacer\b|\bmsi\b'),
      'لابتوب / كمبيوتر',
      true,
    ),
    (RegExp(r'speaker|jbl|soundbar|boombox|سبيكر'), 'سماعة', true),
    (RegExp(r'\btv\b|television|bravia|projector|بروجكتر|شاشة'), 'شاشة / بروجكتر', false),
    (
      RegExp(r'galaxy|redmi|xiaomi|poco|pixel|oppo|vivo|realme|infinix|tecno|huawei|honor|oneplus|nokia|motorola|phone'),
      'جوال',
      true,
    ),
  ];

  /// Type shown to the proctor, and whether it is something a student should not have.
  /// [services] are the 16-bit service numbers in the broadcast.
  static (String, bool) of(String name, List<int> maker, [Set<int> services = const {}]) {
    final n = name.toLowerCase();
    for (final (pattern, kind, suspicious) in _names) {
      if (pattern.hasMatch(n)) return (kind, suspicious);
    }
    for (final service in services) {
      final known = _services[service];
      if (known != null) return known;
    }
    if (maker.length >= 2) {
      final company = maker[0] | (maker[1] << 8);
      if (company == 0x004C) return _apple(maker);
      if (company == 0x0006) return (_microsoft(maker), true);
      final kind = _makers[company];
      if (kind != null) return (kind, true);
    }
    return (name.isEmpty ? unknown : name, false);
  }

  /// Apple packs several messages into one broadcast, each as type, length, payload.
  /// The most telling one names the device.
  static (String, bool) _apple(List<int> maker) {
    final messages = <int, List<int>>{};
    for (var i = 2; i + 1 < maker.length;) {
      final end = i + 2 + maker[i + 1];
      if (end > maker.length) break;
      messages[maker[i]] = maker.sublist(i + 2, end);
      i = end;
    }
    final pairing = messages[0x07];
    if (pairing != null) {
      final model = pairing.length >= 3 ? _airpods[pairing[1] | (pairing[2] << 8)] : null;
      return (model == null ? 'سماعة آبل (AirPods أو Beats)' : 'سماعة $model', true);
    }
    if (messages.containsKey(0x0B)) return ('ساعة آبل', true);
    final nearby = messages[0x10];
    if (nearby != null && nearby.isNotEmpty) {
      return switch (nearby[0] & 0x0F) {
        0x0A => ('ساعة آبل', true), // on the wrist, unlocked
        0x0E => ('آيفون، عليه مكالمة', true),
        0x07 || 0x09 || 0x0B => ('آيفون أو آيباد، شاشته شغّالة', true),
        _ => ('آيفون أو آيباد', true),
      };
    }
    if (messages.containsKey(0x0E) || messages.containsKey(0x0D)) return ('آيفون أو آيباد', true); // hotspot
    if (messages.containsKey(0x0C) || messages.containsKey(0x0F) || messages.containsKey(0x05)) {
      return ('آيفون أو جهاز آبل', true);
    }
    if (messages.containsKey(0x12)) return ('جهاز آبل أو AirTag', true); // Find My
    if (messages.containsKey(0x02)) return ('بيكون ثابت', false); // iBeacon
    if (messages.containsKey(0x09) || messages.containsKey(0x06)) return ('جهاز آبل للبيت (تلفزيون أو سماعة)', false);
    return ('جهاز آبل', true);
  }

  /// Windows and Xbox say what they are in the low five bits of the second byte.
  static String _microsoft(List<int> maker) => switch (maker.length >= 4 ? maker[3] & 0x1F : 0) {
        1 => 'Xbox',
        6 => 'آيفون',
        7 => 'آيباد',
        8 => 'جوال أندرويد',
        9 => 'كمبيوتر مكتبي',
        15 => 'لابتوب',
        _ => 'لابتوب / كمبيوتر',
      };

  static String icon(String kind) {
    if (kind == 'سماعة') return 'speaker';
    if (kind.contains('سماعة')) return 'earbuds';
    if (kind.contains('نظارة')) return 'other';
    if (kind.contains('ساعة')) return 'watch';
    if (kind.contains('لابتوب') || kind.contains('كمبيوتر')) return 'laptop';
    if (kind.contains('تابلت') || kind == 'آيباد') return 'tablet';
    if (kind.contains('شاشة') || kind.contains('تلفزيون')) return 'tv';
    if (kind.contains('آيفون') || kind.contains('جوال') || kind.contains('آبل') || kind.contains('آيباد')) return 'phone';
    return 'other';
  }
}
