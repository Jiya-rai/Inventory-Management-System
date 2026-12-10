/// Money is always stored as integer paise. Never use double for money.
class Money {
  const Money._();

  /// 12345600 -> ₹1,23,456.00 (Indian digit grouping)
  static String format(int paise, {bool symbol = true, bool trimZeros = false}) {
    final neg = paise < 0;
    final abs = paise.abs();
    final rupees = abs ~/ 100;
    final rem = abs % 100;
    var out = _group(rupees);
    if (!(trimZeros && rem == 0)) {
      out = '$out.${rem.toString().padLeft(2, '0')}';
    }
    return '${neg ? '-' : ''}${symbol ? '₹' : ''}$out';
  }

  static String _group(int n) {
    final s = n.toString();
    if (s.length <= 3) return s;
    final last3 = s.substring(s.length - 3);
    var rest = s.substring(0, s.length - 3);
    final parts = <String>[];
    while (rest.length > 2) {
      parts.insert(0, rest.substring(rest.length - 2));
      rest = rest.substring(0, rest.length - 2);
    }
    if (rest.isNotEmpty) parts.insert(0, rest);
    return '${parts.join(',')},$last3';
  }

  /// "1,234.5" -> 123450. Returns null when the text is not a valid amount.
  static int? parse(String input) {
    final s = input.trim().replaceAll(',', '').replaceAll('₹', '').trim();
    if (s.isEmpty) return null;
    final m = RegExp(r'^(\d+)(?:\.(\d{0,3}))?$').firstMatch(s);
    if (m == null) return null;
    final whole = int.parse(m.group(1)!);
    final frac = m.group(2) ?? '';
    int paise;
    if (frac.length <= 2) {
      paise = int.parse(frac.padRight(2, '0'));
    } else {
      paise = int.parse(frac.substring(0, 2));
      if (int.parse(frac[2]) >= 5) paise++;
    }
    return whole * 100 + paise;
  }
}
