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
    0x0075: 'جوال سامسونج',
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
    0x0006: 'لابتوب / كمبيوتر',
  };

  static final _names = <(RegExp, String, bool)>[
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
    // LE Audio services, then Google Fast Pair, which headsets broadcast so a phone can offer to connect.
    if (services.any(const {0x184E, 0x1850, 0x1853}.contains)) return (_earbuds, true);
    if (services.contains(0xFE2C)) return ('سماعة أو ملحق', true);
    if (services.contains(0x180D)) return ('ساعة ذكية', true); // heart rate
    if (maker.length >= 2) {
      final company = maker[0] | (maker[1] << 8);
      if (company == 0x004C) return (_apple(maker.length >= 3 ? maker[2] : 0), true);
      final kind = _makers[company];
      if (kind != null) return (kind, true);
    }
    return (name.isEmpty ? unknown : name, false);
  }

  static String _apple(int message) => switch (message) {
        0x07 => 'سماعة آبل (AirPods)',
        0x10 || 0x0C || 0x0F => 'آيفون أو جهاز آبل',
        0x12 => 'جهاز آبل (قريب)',
        _ => 'جهاز آبل',
      };

  static String icon(String kind) {
    if (kind == 'سماعة') return 'speaker';
    if (kind.contains('سماعة')) return 'earbuds';
    if (kind.contains('ساعة')) return 'watch';
    if (kind.contains('لابتوب')) return 'laptop';
    if (kind.contains('تابلت')) return 'tablet';
    if (kind.contains('شاشة')) return 'tv';
    if (kind.contains('آيفون') || kind.contains('جوال') || kind.contains('آبل')) return 'phone';
    return 'other';
  }
}
