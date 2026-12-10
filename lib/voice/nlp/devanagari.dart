import 'dart:math' as math;

/// Devanagari helpers: normalisation, rough transliteration to Latin and phonetic keys.
/// Shruti writes Hindi in Devanagari and English words in Latin, so product names have to
/// be compared across both scripts.
class Deva {
  const Deva._();

  static const Map<String, String> _precomposed = {
    '\u0958': '\u0915', // क़
    '\u0959': '\u0916', // ख़
    '\u095A': '\u0917', // ग़
    '\u095B': '\u091C', // ज़
    '\u095C': '\u0921', // ड़
    '\u095D': '\u0922', // ढ़
    '\u095E': '\u092B', // फ़
    '\u095F': '\u092F', // य़
  };

  static const Map<String, String> _cons = {
    'क': 'k', 'ख': 'kh', 'ग': 'g', 'घ': 'gh', 'ङ': 'n',
    'च': 'ch', 'छ': 'chh', 'ज': 'j', 'झ': 'jh', 'ञ': 'n',
    'ट': 't', 'ठ': 'th', 'ड': 'd', 'ढ': 'dh', 'ण': 'n',
    'त': 't', 'थ': 'th', 'द': 'd', 'ध': 'dh', 'न': 'n',
    'प': 'p', 'फ': 'ph', 'ब': 'b', 'भ': 'bh', 'म': 'm',
    'य': 'y', 'र': 'r', 'ल': 'l', 'व': 'v', 'ळ': 'l',
    'श': 'sh', 'ष': 'sh', 'स': 's', 'ह': 'h',
  };

  static const Map<String, String> _indep = {
    'अ': 'a', 'आ': 'aa', 'इ': 'i', 'ई': 'ee', 'उ': 'u', 'ऊ': 'oo',
    'ऋ': 'ri', 'ए': 'e', 'ऐ': 'ai', 'ओ': 'o', 'औ': 'au', 'ऑ': 'o', 'ऍ': 'e',
  };

  static const Map<String, String> _matra = {
    'ा': 'aa', 'ि': 'i', 'ी': 'ee', 'ु': 'u', 'ू': 'oo', 'ृ': 'ri',
    'े': 'e', 'ै': 'ai', 'ो': 'o', 'ौ': 'au', 'ॉ': 'o', 'ॅ': 'e',
  };

  /// Lower-case, Devanagari digits -> ASCII, nukta removed, chandrabindu -> anusvara,
  /// danda -> space, zero-width joiners removed. Safe to run on mixed-script text.
  static String normalize(String input) {
    final sb = StringBuffer();
    for (final rune in input.runes) {
      final c = String.fromCharCode(rune);
      if (rune >= 0x0966 && rune <= 0x096F) {
        sb.write(rune - 0x0966);
      } else if (_precomposed.containsKey(c)) {
        sb.write(_precomposed[c]);
      } else if (rune == 0x093C || rune == 0x200C || rune == 0x200D) {
        continue;
      } else if (rune == 0x0901) {
        sb.write('\u0902');
      } else if (rune == 0x0964 || rune == 0x0965) {
        sb.write(' ');
      } else {
        sb.write(c);
      }
    }
    return sb.toString().toLowerCase();
  }

  static String normalizeToken(String t) => normalize(t).trim();

  /// Key used for exact comparisons: normalised, letters and digits only, no spaces.
  static String compareKey(String s) => normalize(s)
      .replaceAll(RegExp(r'[^a-z0-9\u0900-\u097F]'), '');

  /// Rough Devanagari -> Latin. Word-final schwa is dropped. Latin text passes through.
  static String toLatin(String token) {
    final r = [for (final c in token.runes) String.fromCharCode(c)];
    final out = StringBuffer();
    for (var i = 0; i < r.length; i++) {
      final c = r[i];
      final cons = _cons[c];
      if (cons != null) {
        out.write(cons);
        final next = i + 1 < r.length ? r[i + 1] : '';
        final hasMatraOrVirama = _matra.containsKey(next) || next == '\u094D';
        if (!hasMatraOrVirama && next.isNotEmpty) out.write('a');
        continue;
      }
      if (_matra.containsKey(c)) {
        out.write(_matra[c]);
        continue;
      }
      if (c == '\u094D') continue;
      final v = _indep[c];
      if (v != null) {
        out.write(v);
        continue;
      }
      if (c == '\u0902') {
        out.write('n');
        continue;
      }
      if (c == '\u0903') {
        out.write('h');
        continue;
      }
      out.write(c);
    }
    return out.toString();
  }
}

class Phonetics {
  const Phonetics._();

  /// Phonetic key that is equal for "urea" and "यूरिया", "dap" and "डीएपी",
  /// "potash" and "पोटाश", "chawal" and "चावल".
  static String key(String text) {
    final tokens = Deva.normalize(text)
        .split(RegExp(r'\s+'))
        .where((t) => t.isNotEmpty);
    final latin = tokens.map(Deva.toLatin).join();
    return latinKey(latin);
  }

  static String latinKey(String input) {
    var s = input.toLowerCase().replaceAll(RegExp(r'[^a-z0-9]'), '');
    s = s.replaceAll('chh', 'ch');
    s = s
        .replaceAll('ph', 'f')
        .replaceAll('kh', 'k')
        .replaceAll('gh', 'g')
        .replaceAll('bh', 'b')
        .replaceAll('dh', 'd')
        .replaceAll('th', 't')
        .replaceAll('jh', 'j')
        .replaceAll('sh', 's');
    s = s.replaceAllMapped(RegExp(r'c(?!h)'), (_) => 'k');
    s = s.replaceAllMapped(RegExp(r'(?<!c)h'), (_) => '');
    s = s
        .replaceAll('w', 'v')
        .replaceAll('z', 'j')
        .replaceAll('q', 'k')
        .replaceAll('x', 'ks');
    s = s.replaceAll(RegExp(r'[aeiouy]+'), 'a');
    s = s.replaceAllMapped(RegExp(r'([a-z0-9])\1+'), (m) => m.group(1)!);
    if (s.length > 1 && s.endsWith('a')) s = s.substring(0, s.length - 1);
    return s;
  }

  /// Levenshtein distance with an early-out [cap].
  static int distance(String a, String b, {int cap = 3}) {
    if (a == b) return 0;
    if ((a.length - b.length).abs() > cap) return cap + 1;
    var prev = List<int>.generate(b.length + 1, (i) => i);
    for (var i = 1; i <= a.length; i++) {
      final cur = List<int>.filled(b.length + 1, 0);
      cur[0] = i;
      var rowMin = cur[0];
      for (var j = 1; j <= b.length; j++) {
        final cost = a.codeUnitAt(i - 1) == b.codeUnitAt(j - 1) ? 0 : 1;
        cur[j] = math.min(math.min(cur[j - 1] + 1, prev[j] + 1), prev[j - 1] + cost);
        if (cur[j] < rowMin) rowMin = cur[j];
      }
      if (rowMin > cap) return cap + 1;
      prev = cur;
    }
    return prev[b.length];
  }
}
