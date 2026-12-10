import 'devanagari.dart';

/// Hindi / Hinglish / English number words -> numeric values.
/// Shruti writes numbers as words ("तीन सौ"), digits also work ("300").
class Numbers {
  const Numbers._();

  static const String _devWords =
      'शून्य एक दो तीन चार पांच छह सात आठ नौ दस ग्यारह बारह तेरह चौदह पंद्रह सोलह सत्रह अठारह उन्नीस बीस '
      'इक्कीस बाईस तेईस चौबीस पच्चीस छब्बीस सत्ताईस अट्ठाईस उनतीस तीस '
      'इकतीस बत्तीस तैंतीस चौंतीस पैंतीस छत्तीस सैंतीस अड़तीस उनतालीस चालीस '
      'इकतालीस बयालीस तैंतालीस चवालीस पैंतालीस छियालीस सैंतालीस अड़तालीस उनचास पचास '
      'इक्यावन बावन तिरपन चौवन पचपन छप्पन सत्तावन अट्ठावन उनसठ साठ '
      'इकसठ बासठ तिरसठ चौंसठ पैंसठ छियासठ सरसठ अड़सठ उनहत्तर सत्तर '
      'इकहत्तर बहत्तर तिहत्तर चौहत्तर पचहत्तर छिहत्तर सतहत्तर अठहत्तर उन्यासी अस्सी '
      'इक्यासी बयासी तिरासी चौरासी पचासी छियासी सत्तासी अट्ठासी नवासी नब्बे '
      'इक्यानवे बानवे तिरानवे चौरानवे पंचानवे छियानवे सत्तानवे अट्ठानवे निन्यानवे सौ';

  static const Map<String, double> _extraDev = {
    'पाँच': 5, 'पन्द्रह': 15, 'छः': 6, 'छे': 6, 'छै': 6, 'छ': 6, 'अठाईस': 28, 'चौवालीस': 44,
    'तिरेपन': 53, 'सतरह': 17, 'चौदा': 14, 'तेरा': 13, 'पंद्रा': 15, 'नौ': 9,
    'डेढ़': 1.5, 'ढाई': 2.5, 'आधा': 0.5, 'आधी': 0.5, 'सवा': 1.25,
  };

  static const Map<String, double> _roman = {
    'ek': 1, 'do': 2, 'teen': 3, 'char': 4, 'chaar': 4, 'paanch': 5, 'panch': 5, 'pach': 5,
    'chhe': 6, 'che': 6, 'chhah': 6, 'chheh': 6, 'saat': 7, 'sat': 7, 'aath': 8, 'ath': 8,
    'nau': 9, 'nav': 9, 'das': 10, 'dus': 10, 'gyarah': 11, 'gyaarah': 11, 'barah': 12, 'baarah': 12,
    'terah': 13, 'chaudah': 14, 'pandrah': 15, 'solah': 16, 'satrah': 17, 'atharah': 18,
    'unnis': 19, 'bees': 20, 'bis': 20, 'ikkis': 21, 'baais': 22, 'teis': 23, 'chaubis': 24,
    'pachis': 25, 'pachchis': 25, 'pachees': 25, 'chhabbis': 26, 'sattais': 27, 'atthais': 28,
    'untis': 29, 'tees': 30, 'tis': 30, 'battis': 32, 'paintis': 35, 'paintees': 35, 'chalis': 40,
    'paitalis': 45, 'pachas': 50, 'pachaas': 50, 'panchas': 50, 'pachpan': 55, 'saath': 60,
    'painsath': 65, 'sattar': 70, 'pachhattar': 75, 'assi': 80, 'nabbe': 90, 'ninyanve': 99,
    'sau': 100, 'hazaar': 1000, 'hazar': 1000, 'hajar': 1000, 'lakh': 100000,
    'dedh': 1.5, 'dhai': 2.5, 'aadha': 0.5, 'adha': 0.5, 'sava': 1.25,
    // English
    'one': 1, 'two': 2, 'three': 3, 'four': 4, 'five': 5, 'six': 6, 'seven': 7, 'eight': 8,
    'nine': 9, 'ten': 10, 'eleven': 11, 'twelve': 12, 'thirteen': 13, 'fourteen': 14,
    'fifteen': 15, 'sixteen': 16, 'seventeen': 17, 'eighteen': 18, 'nineteen': 19,
    'twenty': 20, 'thirty': 30, 'forty': 40, 'fifty': 50, 'sixty': 60, 'seventy': 70,
    'eighty': 80, 'ninety': 90, 'hundred': 100, 'thousand': 1000,
  };

  static final Map<String, double> _words = _build();

  static Map<String, double> _build() {
    final m = <String, double>{};
    final dev = _devWords.split(' ');
    for (var i = 0; i < dev.length; i++) {
      m[Deva.normalizeToken(dev[i])] = i.toDouble();
    }
    _extraDev.forEach((k, v) => m[Deva.normalizeToken(k)] = v);
    _roman.forEach((k, v) => m[k] = v);
    m['हजार'] = 1000;
    m['हज़ार'] = 1000;
    m[Deva.normalizeToken('हज़ार')] = 1000;
    m['लाख'] = 100000;
    return m;
  }

  static final RegExp _digits = RegExp(r'^\d+(\.\d+)?$');

  static bool isDigits(String t) => _digits.hasMatch(t);

  static bool isMultiplier(String t) {
    final v = _words[t];
    return v != null && v >= 100 && !isDigits(t);
  }

  static bool isHalfPrefix(String t) =>
      t == 'sadhe' || t == 'saadhe' || t == Deva.normalizeToken('साढे') || t == Deva.normalizeToken('साढ़े');

  /// Words that are numbers but also common verbs; only counted as numbers when
  /// they are followed by a unit or currency word.
  static bool isAmbiguousWord(String t) => t == 'do' || t == Deva.normalizeToken('दो');

  static bool isNumberWord(String t) => _words.containsKey(t) || isHalfPrefix(t);

  /// Combine consecutive number tokens: [तीन, सौ] -> 300, [ek, hazaar, teen, sau, pachas] -> 1350.
  static double? value(List<String> toks) {
    if (toks.isEmpty) return null;
    if (toks.length == 1 && isDigits(toks[0])) return double.parse(toks[0]);
    var total = 0.0;
    var cur = 0.0;
    var half = false;
    var any = false;
    for (final t in toks) {
      if (isHalfPrefix(t)) {
        half = true;
        continue;
      }
      double? v;
      if (isDigits(t)) {
        v = double.parse(t);
      } else {
        v = _words[t];
      }
      if (v == null) return null;
      any = true;
      if (!isDigits(t) && v == 100) {
        cur = (cur == 0 ? 1 : cur) * 100;
      } else if (!isDigits(t) && (v == 1000 || v == 100000)) {
        total += (cur == 0 ? 1 : cur) * v;
        cur = 0;
      } else {
        cur += v + (half ? 0.5 : 0);
        half = false;
      }
    }
    return any ? total + cur : null;
  }
}
