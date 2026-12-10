import 'devanagari.dart';

/// Common Hindi/English names for shop products, offered as SUGGESTIONS when adding a product.
/// Nothing is added unless the shopkeeper taps "Add suggested voice names".
class SeedAliases {
  const SeedAliases._();

  static const Map<String, List<String>> entries = {
    'urea': ['urea', 'यूरिया', 'yuriya'],
    'dap': ['dap', 'डीएपी', 'डाई अमोनियम फॉस्फेट'],
    'mop': ['mop', 'एमओपी', 'potash', 'पोटाश'],
    'ssp': ['ssp', 'एसएसपी', 'super phosphate', 'सुपर फॉस्फेट'],
    'npk': ['npk', 'एनपीके'],
    'zinc': ['zinc', 'जिंक', 'जिंक सल्फेट'],
    'gypsum': ['gypsum', 'जिप्सम'],
    'sulphur': ['sulphur', 'sulfur', 'सल्फर', 'गंधक'],
    'boron': ['boron', 'बोरॉन'],
    'chawal': ['chawal', 'चावल', 'rice'],
    'gehun': ['gehun', 'गेहूं', 'wheat'],
    'atta': ['atta', 'आटा'],
    'cheeni': ['cheeni', 'चीनी', 'sugar'],
    'dal': ['dal', 'दाल'],
    'tel': ['tel', 'तेल', 'oil'],
    'namak': ['namak', 'नमक', 'salt'],
    'cement': ['cement', 'सीमेंट'],
    'pipe': ['pipe', 'पाइप'],
  };

  /// Aliases for a product name (e.g. "Urea 46%" -> urea, यूरिया, yuriya). Empty when unknown.
  static List<String> suggest(String productName) {
    final tokens = Deva.normalize(productName)
        .split(RegExp(r'[\s()\-/,]+'))
        .where((t) => t.length >= 2)
        .toList();
    final out = <String>[];
    for (final e in entries.values) {
      final keys = e.map(Phonetics.key).toSet();
      for (final t in tokens) {
        if (keys.contains(Phonetics.key(t))) {
          for (final a in e) {
            if (!out.contains(a)) out.add(a);
          }
          break;
        }
      }
    }
    final own = productName.trim().toLowerCase();
    out.removeWhere((a) => a.toLowerCase() == own);
    return out;
  }
}
