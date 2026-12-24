import '../l10n/l10n.dart';

/// The picture shown beside a device in the list.
enum DeviceShape { earbuds, speaker, watch, laptop, tablet, tv, phone, other }

/// One kind of device: its name in the app's language, and its picture.
class _Kind {
  final String Function(AppLocalizations l) label;
  final DeviceShape shape;
  const _Kind(this.label, this.shape);

  _Kind.headphones(String brand) : this((l) => l.deviceHeadphonesBy(brand), DeviceShape.earbuds);
  _Kind.phone(String brand) : this((l) => l.devicePhoneBy(brand), DeviceShape.phone);
  _Kind.watch(String brand) : this((l) => l.deviceWatchBy(brand), DeviceShape.watch);
  _Kind.tracker(String brand) : this((l) => l.deviceTrackerBy(brand), DeviceShape.other);
  _Kind.device(String brand) : this((l) => l.deviceBy(brand), DeviceShape.other);
}

/// Works out what a nearby device is from what it broadcasts.
/// Numbers come from the Bluetooth SIG lists of company and service identifiers.
abstract final class DeviceKind {
  static String get unknown => tr.deviceUnknown;

  static final _earbuds = _Kind((l) => l.deviceEarbuds, DeviceShape.earbuds);
  static final _hearing = _Kind((l) => l.deviceHearingAid, DeviceShape.earbuds);
  static final _smartWatch = _Kind((l) => l.deviceSmartWatch, DeviceShape.watch);
  static final _androidPhone = _Kind((l) => l.deviceAndroidPhone, DeviceShape.phone);
  static final _iphone = _Kind((l) => l.deviceIphone, DeviceShape.phone);
  static final _iphoneOrIpad = _Kind((l) => l.deviceIphoneOrIpad, DeviceShape.phone);
  static final _appleWatch = _Kind((l) => l.deviceAppleWatch, DeviceShape.watch);
  static final _beacon = _Kind((l) => l.deviceBeacon, DeviceShape.other);
  static final _computer = _Kind((l) => l.deviceComputer, DeviceShape.laptop);

  static final Map<int, _Kind> _makers = {
    // Headsets and earbuds
    0x009E: _Kind.headphones('Bose'),
    0x0057: _Kind.headphones('JBL'),
    0x075A: _Kind.headphones('JBL'),
    0x0055: _Kind.headphones('Plantronics'),
    0x0494: _Kind.headphones('Sennheiser'),
    0x0618: _Kind.headphones('Audio-Technica'),
    0x065A: _Kind.headphones('Marshall'),
    0x07C9: _Kind.headphones('Skullcandy'),
    0x07E0: _Kind.headphones('Edifier'),
    0x00CC: _Kind.headphones('Beats'),
    0x0CC2: _Kind.headphones('Anker'),
    0x0103: _Kind.headphones('Bang & Olufsen'),
    0x02B0: _earbuds, // Bestechnic: chips inside many low-cost earbuds
    0x012D: _Kind.device('Sony'),
    0x0CCB: _Kind.device('Nothing'),
    // Hearing-aid makers: the proctor should ask before treating it as cheating
    0x0067: _hearing, // GN Hearing
    0x00BA: _hearing, // Starkey
    0x0107: _hearing, // Demant (Oticon)
    0x01E0: _hearing, // WS Audiology (Widex, Signia)
    0x0282: _hearing, // Sonova (Phonak)
    // Phones
    0x0075: _Kind((l) => l.deviceSamsung, DeviceShape.other), // phones, earbuds and watches share it
    0x00E0: _androidPhone,
    0x038F: _Kind((l) => l.deviceXiaomiPhone, DeviceShape.phone),
    0x027D: _Kind((l) => l.deviceHuaweiPhone, DeviceShape.phone),
    0x09C6: _Kind.phone('Honor'),
    0x079A: _Kind.phone('Oppo'),
    0x072F: _Kind.phone('OnePlus'),
    0x0837: _Kind.phone('Vivo'),
    0x08A4: _Kind.phone('Realme'),
    0x0942: _Kind((l) => l.deviceInfinixTecnoPhone, DeviceShape.phone),
    // Watches and computers
    0x0087: _Kind.watch('Garmin'),
    0x0157: _Kind.watch('Amazfit'),
    0x0171: _Kind((l) => l.deviceAmazon, DeviceShape.other),
    0x01AB: _Kind((l) => l.deviceMeta, DeviceShape.other),
    0x02E5: _Kind((l) => l.deviceEsp32, DeviceShape.other),
  };

  /// Services that name the kind of device, and whether a student should not have it.
  static final Map<int, (_Kind, bool)> _services = {
    0x184E: (_earbuds, true), // LE Audio
    0x1850: (_earbuds, true),
    0x1853: (_earbuds, true),
    0xFE2C: (_Kind((l) => l.deviceEarbudsOrAccessory, DeviceShape.earbuds), true), // Google Fast Pair
    0x180D: (_smartWatch, true), // heart rate
    0xFEE0: (_Kind((l) => l.deviceXiaomiBand, DeviceShape.watch), true),
    0xFEF3: (_androidPhone, true), // Google Nearby
    0x1812: (_Kind((l) => l.deviceKeyboardMouse, DeviceShape.other), true),
    0xFEED: (_Kind.tracker('Tile'), false),
    0xFEEC: (_Kind.tracker('Tile'), false),
    0xFD5A: (_Kind.tracker('SmartTag'), false),
    0xFEAA: (_beacon, false), // Eddystone
    0xFE95: (_Kind((l) => l.deviceXiaomi, DeviceShape.other), false),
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

  static final _names = <(RegExp, _Kind, bool)>[
    // Before earbuds: camera glasses also carry audio names.
    (
      RegExp(r'ray-?ban|meta (view|glass|wayfarer)|oakley|xreal|rokid|echo frames|spectacles|smart ?glass|نظار'),
      _Kind((l) => l.deviceSmartGlasses, DeviceShape.other),
      true,
    ),
    (
      RegExp(r'airpods|buds|earbud|headphone|headset|earphone|سماع|\btws\b|soundcore|jabra|\bbose\b|beats|sennheiser|'
          r'skullcandy|\bqcy\b|haylou|edifier|thinkplus|oraimo|\bw[hf]-'),
      _earbuds,
      true,
    ),
    (RegExp(r'watch|band\b|ساعة|fitbit|amazfit'), _smartWatch, true),
    (RegExp(r'iphone'), _iphone, true),
    (RegExp(r'ipad|\btab\b|tablet|galaxy tab|matepad'), _Kind((l) => l.deviceTablet, DeviceShape.tablet), true),
    (
      RegExp(r'macbook|imac|laptop|notebook|desktop|\bpc\b|thinkpad|surface|vivobook|zenbook|ideapad|inspiron|latitude|'
          r'pavilion|elitebook|galaxy book|legion|\brog\b|predator|aspire|dell|lenovo|\bhp\b|asus|\bacer\b|\bmsi\b'),
      _computer,
      true,
    ),
    (RegExp(r'speaker|jbl|soundbar|boombox|سبيكر'), _Kind((l) => l.deviceSpeaker, DeviceShape.speaker), true),
    (RegExp(r'\btv\b|television|bravia|projector|بروجكتر|شاشة'), _Kind((l) => l.deviceScreen, DeviceShape.tv), false),
    (
      RegExp(r'galaxy|redmi|xiaomi|poco|pixel|oppo|vivo|realme|infinix|tecno|huawei|honor|oneplus|nokia|motorola|phone'),
      _Kind((l) => l.devicePhone, DeviceShape.phone),
      true,
    ),
  ];

  /// Name shown to the proctor, whether it is something a student should not have, and its picture.
  /// [services] are the 16-bit service numbers in the broadcast.
  static (String, bool, DeviceShape) of(String name, List<int> maker, [Set<int> services = const {}]) {
    final (kind, suspicious) = _classify(name.toLowerCase(), maker, services);
    if (kind == null) return (name.isEmpty ? unknown : name, false, DeviceShape.other);
    return (kind.label(tr), suspicious, kind.shape);
  }

  static (_Kind?, bool) _classify(String name, List<int> maker, Set<int> services) {
    for (final (pattern, kind, suspicious) in _names) {
      if (pattern.hasMatch(name)) return (kind, suspicious);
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
    return (null, false);
  }

  /// Apple packs several messages into one broadcast, each as type, length, payload.
  /// The most telling one names the device.
  static (_Kind, bool) _apple(List<int> maker) {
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
      return (
        _Kind((l) => model == null ? l.deviceAppleEarbuds : l.deviceEarbudsModel(model), DeviceShape.earbuds),
        true,
      );
    }
    if (messages.containsKey(0x0B)) return (_appleWatch, true);
    final nearby = messages[0x10];
    if (nearby != null && nearby.isNotEmpty) {
      return switch (nearby[0] & 0x0F) {
        0x0A => (_appleWatch, true), // on the wrist, unlocked
        0x0E => (_Kind((l) => l.deviceIphoneOnCall, DeviceShape.phone), true),
        0x07 || 0x09 || 0x0B => (_Kind((l) => l.deviceIphoneIpadScreenOn, DeviceShape.phone), true),
        _ => (_iphoneOrIpad, true),
      };
    }
    if (messages.containsKey(0x0E) || messages.containsKey(0x0D)) return (_iphoneOrIpad, true); // hotspot
    if (messages.containsKey(0x0C) || messages.containsKey(0x0F) || messages.containsKey(0x05)) {
      return (_Kind((l) => l.deviceIphoneOrApple, DeviceShape.phone), true);
    }
    if (messages.containsKey(0x12)) return (_Kind((l) => l.deviceAppleOrAirTag, DeviceShape.phone), true); // Find My
    if (messages.containsKey(0x02)) return (_beacon, false); // iBeacon
    if (messages.containsKey(0x09) || messages.containsKey(0x06)) {
      return (_Kind((l) => l.deviceAppleHome, DeviceShape.tv), false);
    }
    return (_Kind((l) => l.deviceApple, DeviceShape.phone), true);
  }

  /// Windows and Xbox say what they are in the low five bits of the second byte.
  static _Kind _microsoft(List<int> maker) => switch (maker.length >= 4 ? maker[3] & 0x1F : 0) {
        1 => _Kind((_) => 'Xbox', DeviceShape.other),
        6 => _iphone,
        7 => _Kind((l) => l.deviceIpad, DeviceShape.tablet),
        8 => _androidPhone,
        9 => _Kind((l) => l.deviceDesktop, DeviceShape.laptop),
        15 => _Kind((l) => l.deviceLaptop, DeviceShape.laptop),
        _ => _computer,
      };
}
