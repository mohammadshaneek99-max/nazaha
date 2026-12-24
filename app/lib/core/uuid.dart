/// Sixteen bytes as 8-4-4-4-12 hex text; a shorter list is padded with zeros.
String uuidText(List<int> bytes) {
  final b = List<int>.filled(16, 0)..setRange(0, bytes.length, bytes);
  final h = b.map((e) => e.toRadixString(16).padLeft(2, '0')).join();
  return '${h.substring(0, 8)}-${h.substring(8, 12)}-${h.substring(12, 16)}-${h.substring(16, 20)}-${h.substring(20)}';
}
