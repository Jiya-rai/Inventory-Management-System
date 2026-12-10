import '../../domain/enums.dart';
import '../../domain/models.dart';
import 'lexicon.dart';
import 'voice_draft.dart';

/// Turns the spoken unit / rate of a draft into a real unit + rate for ONE product.
/// Used by the parser and again by the confirmation screen when the user picks another product.
class DraftResolver {
  const DraftResolver._();

  static UnitOption? _implicit(String spoken, String baseUnit, List<UnitOption> units) {
    final baseCanon = Lexicon.canonUnit(baseUnit);
    for (final fam in [Lexicon.weightFamily, Lexicon.volumeFamily]) {
      final s = fam[spoken];
      final b = fam[baseCanon];
      if (s != null && b != null) {
        final factor = (s * 1000 + b ~/ 2) ~/ b;
        return UnitOption(name: Lexicon.unitDisplay(spoken), factorMilli: factor);
      }
    }
    return null;
  }

  static UnitOption? _find(String canon, String baseUnit, List<UnitOption> units) {
    for (final u in units) {
      if (Lexicon.canonUnit(u.name) == canon) return u;
    }
    return _implicit(canon, baseUnit, units);
  }

  static ResolvedLine resolve({
    required VoiceDraft draft,
    required List<UnitOption> units,
    required String baseUnit,
    required bool needsRate,
  }) {
    final flags = <DraftField>{};
    final notes = <String>[];
    final fallback = units.firstWhere((u) => u.isDefault, orElse: () => units.first);

    UnitOption unit = fallback;
    if (draft.spokenUnit != null) {
      final found = _find(draft.spokenUnit!, baseUnit, units);
      if (found != null) {
        unit = found;
      } else {
        flags.add(DraftField.unit);
        notes.add('Unit "${draft.spokenUnit}" is not set up for this product, using ${fallback.name}');
      }
    } else if (draft.qtyMilli != null) {
      flags.add(DraftField.unit);
      notes.add('No unit was said, using ${fallback.name}');
    }

    int? rate;
    int? ambiguous;
    if (needsRate && draft.rateAmountPaise != null) {
      final amount = draft.rateAmountPaise!;
      if (draft.rateUnit != null) {
        final ru = _find(draft.rateUnit!, baseUnit, units);
        if (ru == null) {
          ambiguous = amount;
          flags.add(DraftField.rate);
          notes.add('Rate unit "${draft.rateUnit}" is not set up for this product');
        } else {
          rate = (amount * unit.factorMilli + ru.factorMilli ~/ 2) ~/ ru.factorMilli;
        }
      } else if (draft.amountIsTotal == true && draft.qtyMilli != null && draft.qtyMilli! > 0) {
        rate = (amount * 1000 + draft.qtyMilli! ~/ 2) ~/ draft.qtyMilli!;
        flags.add(DraftField.rate);
        notes.add('"Total" was said, so the rate is worked out from the total amount');
      } else {
        ambiguous = amount;
        flags.add(DraftField.rate);
        notes.add('Amount was said without "per ${unit.name}" or "total" - choose which one it is');
      }
    }
    return ResolvedLine(
      unit: unit,
      ratePaise: rate,
      ambiguousAmountPaise: ambiguous,
      uncertain: flags,
      notes: notes,
    );
  }
}
