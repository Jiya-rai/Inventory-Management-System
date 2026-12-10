/// Quantities are stored as integer "milli" units (1 kg = 1000, 2.5 bag = 2500).
class Qty {
  const Qty._();

  static String format(int milli) {
    final neg = milli < 0;
    final a = milli.abs();
    final whole = a ~/ 1000;
    final frac = a % 1000;
    var s = '$whole';
    if (frac != 0) {
      s += '.${frac.toString().padLeft(3, '0').replaceFirst(RegExp(r'0+$'), '')}';
    }
    return neg ? '-$s' : s;
  }

  /// "2.5" -> 2500. Max 3 decimals. Returns null when invalid.
  static int? parse(String input) {
    final s = input.trim().replaceAll(',', '');
    if (s.isEmpty) return null;
    final m = RegExp(r'^(\d+)(?:\.(\d{0,3}))?$').firstMatch(s);
    if (m == null) return null;
    final whole = int.parse(m.group(1)!);
    final frac = (m.group(2) ?? '').padRight(3, '0');
    return whole * 1000 + int.parse(frac);
  }

  /// Convert a quantity expressed in some unit into base-unit milli.
  /// qtyMilli: quantity in that unit (milli). factorMilli: base units per 1 unit (milli).
  static int toBase(int qtyMilli, int factorMilli) =>
      (qtyMilli * factorMilli + 500) ~/ 1000;
}
