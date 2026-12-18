import 'dart:typed_data';

import 'package:flutter/foundation.dart';

/// كاشف الأجهزة: يجمع إشارات البلوتوث حول جوال المراقب ويرتّبها من الأقوى للأضعف.
///
/// حدود معروفة (مكتوبة بصراحة للمراقب بالشاشة):
///  - جهاز مطفأ أو بلوتوثه مسكّر ما بيطلع إشارة، فما بينكشف هون (فحص الطالب بالمغناطيس بيغطي جزء منه).
///  - الجوالات بتغيّر عنوانها كل فترة، فنفس الجهاز ممكن يطلع بعنوانين على مدى ربع ساعة.
///  - جوال الطالب المقفول نفسه ممكن يطلع بإشارات غير إشارة نزاهة، فالقائمة دليل للتفتيش، مش حكم.
class RadarDevice {
  final String id;
  String name;
  String kind;
  bool suspicious; // جوال/سماعة/ساعة: الأجهزة اللي بتنفع للغش
  double rssi; // منعّمة
  int best;
  int hits = 0;
  DateTime lastSeen;

  RadarDevice({
    required this.id,
    required this.name,
    required this.kind,
    required this.suspicious,
    required this.rssi,
    required this.best,
    required this.lastSeen,
  });

  /// تقدير تقريبي للمسافة من قوة الإشارة. البلوتوث بيتأثر بالأجسام، فهو تقدير مش قياس.
  String get distance {
    if (rssi >= -55) return 'قريب جداً';
    if (rssi >= -70) return 'قريب';
    if (rssi >= -82) return 'متوسط';
    return 'بعيد';
  }

  /// من 0 (بعيد) إلى 1 (لاصق بالجوال).
  double get level => ((rssi + 95) / 60).clamp(0.0, 1.0);
}

class DeviceRadar extends ChangeNotifier {
  DeviceRadar({DateTime Function()? clock}) : _now = clock ?? DateTime.now;

  final DateTime Function() _now;
  final Map<String, RadarDevice> _all = {};

  /// أجهزة المراقب والقاعة اللي انحفظت قبل دخول الطلاب. بتضل محفوظة طول ما التطبيق مفتوح لنفس الجلسة.
  static final Map<String, Set<String>> _ignoredBySession = {};
  String _session = '';
  Set<String> get _ignored => _ignoredBySession.putIfAbsent(_session, () => <String>{});

  static const int minRssi = -92; // أضعف من هيك ضجيج من برا القاعة
  static const Duration stale = Duration(seconds: 12);
  static const int minHits = 2; // جهاز لازم ينسمع مرتين على الأقل عشان ما نعرض ضجيج لحظي

  void bindSession(String sessionId) => _session = sessionId;

  int get ignoredCount => _ignored.length;

  /// كل إعلان بلوتوث بيمر من هون. isNazaha: إعلان نزاهة (جوال طالب أو مراقب) فما بنعدّه.
  void feed({
    required String id,
    required String name,
    required int rssi,
    required Uint8List manufacturerData,
    bool isNazaha = false,
  }) {
    if (isNazaha || rssi < minRssi || rssi >= 0) return;
    final now = _now();
    final d = _all[id];
    if (d == null) {
      final c = classify(name, manufacturerData);
      _all[id] = RadarDevice(
        id: id, name: name, kind: c.$1, suspicious: c.$2,
        rssi: rssi.toDouble(), best: rssi, lastSeen: now,
      )..hits = 1;
    } else {
      // إذا الجهاز غاب، منبلش التنعيم من جديد بدل ما نسحب قراءة قديمة.
      final fresh = now.difference(d.lastSeen) > const Duration(seconds: 5);
      d.rssi = fresh ? rssi.toDouble() : d.rssi * 0.65 + rssi * 0.35;
      if (rssi > d.best) d.best = rssi;
      d.hits++;
      d.lastSeen = now;
      if (name.isNotEmpty && d.name.isEmpty) {
        final c = classify(name, manufacturerData);
        d
          ..name = name
          ..kind = c.$1
          ..suspicious = c.$2;
      }
    }
    notifyListeners();
  }

  RadarDevice? byId(String id) => _all[id];

  bool isFresh(RadarDevice d) => _now().difference(d.lastSeen) <= stale;

  /// الأجهزة الحالية غير المتجاهلة، الأقوى أولاً.
  List<RadarDevice> visible() {
    final now = _now();
    _all.removeWhere((_, d) => now.difference(d.lastSeen) > const Duration(minutes: 2));
    final list = _all.values
        .where((d) => d.hits >= minHits && now.difference(d.lastSeen) <= stale && !_ignored.contains(d.id))
        .toList()
      ..sort((a, b) => b.rssi.compareTo(a.rssi));
    return list;
  }

  /// «القاعة فاضية»: كل جهاز ظاهر هسا (جهاز المراقب، البروجكتر...) بنتجاهله.
  int ignoreCurrent() {
    final v = visible();
    _ignored.addAll(v.map((d) => d.id));
    notifyListeners();
    return v.length;
  }

  void ignore(String id) {
    _ignored.add(id);
    notifyListeners();
  }

  void clearIgnored() {
    _ignored.clear();
    notifyListeners();
  }

  @visibleForTesting
  static void resetAll() => _ignoredBySession.clear();

  /// نوع الجهاز من بيانات الشركة المصنّعة واسمه. تقدير، مش تأكيد.
  static (String, bool) classify(String name, Uint8List md) {
    final n = name.toLowerCase();
    if (RegExp(r'airpods|buds|earbud|headphone|headset|earphone|سماع').hasMatch(n)) return ('سماعات', true);
    if (RegExp(r'watch|band|ساعة').hasMatch(n)) return ('ساعة ذكية', true);
    if (md.length >= 2) {
      final company = md[0] | (md[1] << 8);
      switch (company) {
        case 0x004C:
          final sub = md.length >= 3 ? md[2] : 0;
          if (sub == 0x07) return ('سماعات آبل', true);
          if (sub == 0x10 || sub == 0x0C || sub == 0x0F) return ('جهاز آبل (آيفون/آيباد)', true);
          if (sub == 0x12) return ('جهاز آبل (Find My)', true);
          return ('جهاز آبل', true);
        case 0x0075:
          return ('جهاز سامسونج', true);
        case 0x00E0:
          return ('جهاز أندرويد', true);
        case 0x038F:
          return ('جهاز شاومي', true);
        case 0x027D:
          return ('جهاز هواوي', true);
        case 0x0006:
          return ('لابتوب ويندوز', false);
      }
    }
    if (name.isNotEmpty) return (name, false);
    return ('جهاز غير معروف', false);
  }
}
