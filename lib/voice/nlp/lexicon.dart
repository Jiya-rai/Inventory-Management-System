import 'devanagari.dart';

/// Hindi / Hinglish word lists used by the command parser. Every key is normalised with
/// [Deva.normalizeToken] so Devanagari spelling variants (nukta, chandrabindu) all match.
class Lexicon {
  const Lexicon._();

  static String _n(String s) => Deva.normalizeToken(s);
  static Set<String> _set(Iterable<String> xs) => xs.map(_n).toSet();

  // ------------------------------------------------------------ units
  static const Map<String, List<String>> _unitWords = {
    'bag': ['bora', 'boru', 'bori', 'बोरा', 'बोरी', 'bag', 'bags', 'बैग', 'बेग', 'katta', 'कट्टा', 'sack', 'सैक'],
    'kg': ['kg', 'kgs', 'kilo', 'kilos', 'किलो', 'किलोग्राम', 'kilogram', 'केजी'],
    'g': ['gram', 'grams', 'gm', 'gms', 'ग्राम'],
    'qtl': ['quintal', 'qtl', 'क्विंटल', 'क्विन्टल'],
    'ton': ['ton', 'tonne', 'टन'],
    'ltr': ['litre', 'liter', 'ltr', 'लीटर', 'लिटर'],
    'ml': ['ml', 'मिली'],
    'pkt': ['packet', 'pkt', 'पैकेट', 'पैकट', 'पेकेट'],
    'box': ['box', 'बॉक्स', 'peti', 'पेटी', 'carton', 'कार्टन', 'dabba', 'डिब्बा'],
    'pcs': ['piece', 'pieces', 'pcs', 'pc', 'पीस', 'नग', 'nag'],
    'btl': ['bottle', 'bottles', 'बोतल', 'botal'],
    'dozen': ['dozen', 'दर्जन', 'darjan'],
    'bundle': ['bundle', 'बंडल'],
  };

  static final Map<String, String> _unitIndex = {
    for (final e in _unitWords.entries)
      for (final w in e.value) _n(w): e.key,
  };

  /// "बोरा" / "bora" / "Bag" -> "bag". Unknown words return null.
  static String? unitOf(String token) => _unitIndex[_n(token)];

  /// Canonical form for a product's own unit name ("Bag (50 kg)" -> "bag"), falling back to
  /// the lower-case name when it is not a known unit.
  static String canonUnit(String name) {
    final n = _n(name);
    final direct = _unitIndex[n];
    if (direct != null) return direct;
    final first = n.split(RegExp(r'[\s(]+')).firstWhere((s) => s.isNotEmpty, orElse: () => n);
    return _unitIndex[first] ?? n;
  }

  static String unitDisplay(String canon) {
    switch (canon) {
      case 'bag':
        return 'Bag';
      case 'pkt':
        return 'Packet';
      case 'btl':
        return 'Bottle';
      default:
        return canon;
    }
  }

  /// Size of known units in the smallest unit of their family (g or ml).
  static const Map<String, int> weightFamily = {'g': 1, 'kg': 1000, 'qtl': 100000, 'ton': 1000000};
  static const Map<String, int> volumeFamily = {'ml': 1, 'ltr': 1000};

  // ------------------------------------------------------------ words
  static final Set<String> currency = _set([
    'rupaye', 'rupay', 'rupaya', 'rupee', 'rupees', 'rupiya', 'rupya', 'rs', 'inr', 'ru',
    'रुपये', 'रुपया', 'रुपए', 'रुपै', 'रूपये', 'रूपया', 'रु', 'रू', 'रुपय'
  ]);

  static final Set<String> perWords = _set([
    'per', 'prati', 'प्रति', 'ka', 'का', 'ki', 'की', 'ke', 'के', 'har', 'हर', 'hr', 'each',
    'pe', 'पे', 'par', 'पर', 'ek', 'एक'
  ]);

  static final Set<String> totalWords =
      _set(['total', 'kul', 'कुल', 'poora', 'pura', 'पूरा', 'sab', 'सब', 'sabka', 'सबका']);

  static final Set<String> honorifics =
      _set(['ji', 'जी', 'bhai', 'भाई', 'sahab', 'साहब', 'saab', 'sir', 'madam']);

  static final Set<String> filler = _set([
    'ka', 'ki', 'ke', 'ko', 'se', 'mein', 'me', 'main', 'par', 'per', 'pe', 'ne', 'hai', 'hain',
    'tha', 'thi', 'kar', 'karo', 'karna', 'aur', 'bhi', 'stock', 'maal', 'item', 'wala', 'wali',
    'paise', 'rate', 'bhav', 'dena', 'do', 'de', 'lo', 'likho', 'likh', 'entry', 'bill', 'banao',
    'bana', 'add', 'ek', 'mujhe', 'humne', 'maine', 'aaj', 'abhi', 'please', 'the', 'of', 'for',
    'का', 'की', 'के', 'को', 'से', 'में', 'पर', 'पे', 'ने', 'है', 'हैं', 'था', 'थी', 'कर', 'करो',
    'करना', 'और', 'भी', 'स्टॉक', 'माल', 'आइटम', 'वाला', 'वाली', 'पैसे', 'रेट', 'भाव', 'देना',
    'दो', 'दे', 'लो', 'लिखो', 'लिख', 'एंट्री', 'बिल', 'बनाओ', 'बना', 'एक', 'मुझे', 'हमने', 'मैंने',
    'आज', 'अभी', 'ho', 'gaya', 'gayi', 'gaye', 'hua', 'hui', 'hue', 'हो', 'गया', 'गयी', 'गई', 'गए', 'हुआ', 'हुई', 'हुए'
  ]);

  static final Set<String> creditWords = _set(
      ['udhar', 'udhaar', 'उधार', 'baki', 'baaki', 'बाकी', 'credit', 'क्रेडिट', 'khata', 'खाता']);
  static final Set<String> cashWords =
      _set(['cash', 'कैश', 'nakad', 'nagad', 'नकद', 'नगद']);
  static final Set<String> upiWords = _set([
    'upi', 'यूपीआई', 'यूपीआइ', 'gpay', 'googlepay', 'phonepe', 'paytm', 'फोनपे', 'पेटीएम', 'जीपे'
  ]);
  static final Set<String> cardWords = _set(['card', 'कार्ड']);

  // ------------------------------------------------------------ intents
  static bool _startsAny(String t, List<String> stems) => stems.any((s) => t.startsWith(_n(s)));
  static bool _isAny(String t, List<String> words) => words.any((w) => t == _n(w));

  static bool isSale(String t) =>
      _startsAny(t, ['bech', 'बेच', 'bikri', 'बिक्री', 'sold', 'sale', 'sell']) ||
      _isAny(t, ['bika', 'bike', 'diya', 'diye', 'दिया', 'दिए', 'दिये', 'बिका', 'बिके']);

  static bool isPurchase(String t) =>
      _startsAny(t, ['kharid', 'khareed', 'खरीद', 'खरिद', 'purchase', 'bought', 'buy', 'mangaya', 'mangwaya', 'मंगाया', 'मंगवाया']) ||
      _isAny(t, ['liya', 'liye', 'लिया', 'लिए', 'लिये']);

  static bool isWapas(String t) =>
      _startsAny(t, ['wapas', 'vapas', 'वापस', 'return', 'रिटर्न']);

  static bool isArrived(String t) =>
      _isAny(t, ['aaya', 'aaye', 'aayi', 'aya', 'aye', 'आया', 'आए', 'आई', 'आये', 'mila', 'mile', 'मिला', 'मिले']);

  static bool isSentBack(String t) =>
      _isAny(t, ['kiya', 'kiye', 'किया', 'किये', 'किए', 'bheja', 'bheje', 'भेजा', 'भेजे', 'lautaya', 'लौटाया']);

  static bool isAdjust(String t) =>
      _startsAny(t, ['adjust', 'एडजस्ट', 'एड्जस्ट', 'sudhar', 'सुधार', 'correct']) ||
      _isAny(t, ['thik', 'ठीक', 'set', 'सेट']);

  static bool isIncrease(String t) =>
      _startsAny(t, ['badha', 'बढा', 'jod', 'जोड', 'jyada', 'ज्यादा', 'zyada']) ||
      _isAny(t, ['add', 'plus', 'badhao', 'बढाओ']);

  static bool isDecrease(String t) =>
      _startsAny(t, ['ghata', 'घटा', 'hata', 'हटा', 'nikal', 'निकाल', 'kaat', 'काट']) ||
      _isAny(t, ['kam', 'कम', 'minus', 'less']);

  static bool isDamage(String t) =>
      _startsAny(t, ['kharab', 'खराब', 'toot', 'टूट', 'damage', 'phat', 'फट', 'phoot', 'फूट', 'leak']) ||
      _isAny(t, ['sada', 'सडा']);

  static bool isExpired(String t) =>
      _startsAny(t, ['expire', 'expiry', 'एक्सपायर', 'expaire']);

  static bool isOpening(String t) =>
      _startsAny(t, ['opening', 'ओपनिंग', 'shuru', 'शुरू', 'शुरु', 'shuruati', 'शुरुआती']);

  static bool isIntentWord(String t) =>
      isSale(t) || isPurchase(t) || isWapas(t) || isArrived(t) || isSentBack(t) ||
      isAdjust(t) || isIncrease(t) || isDecrease(t) || isDamage(t) || isExpired(t) || isOpening(t);

  /// Words that can never be part of a product or person name.
  static bool isNoise(String t) =>
      filler.contains(t) || currency.contains(t) || perWords.contains(t) ||
      totalWords.contains(t) || creditWords.contains(t) || cashWords.contains(t) ||
      upiWords.contains(t) || cardWords.contains(t) || honorifics.contains(t) ||
      _unitIndex.containsKey(t) || isIntentWord(t);
}
