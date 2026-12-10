import '../../domain/enums.dart';
import '../../domain/models.dart';
import 'devanagari.dart';
import 'draft_resolver.dart';
import 'lexicon.dart';
import 'numbers.dart';
import 'vocabulary.dart';
import 'voice_draft.dart';

class Tokenizer {
  const Tokenizer._();

  static List<String> tokens(String text) {
    var s = Deva.normalize(text);
    s = s.replaceAll('₹', ' rs ');
    // split letter/digit boundaries: "10bora" -> "10 bora"
    s = s.replaceAllMapped(
        RegExp(r'(?<=[0-9])(?=[a-z\u0900-\u097F])|(?<=[a-z\u0900-\u097F])(?=[0-9])'), (_) => ' ');
    s = s.replaceAll(RegExp(r'[,;:!?|"()\[\]{}/\\*#@&+=<>~`^_]'), ' ');
    final raw = s
        .split(RegExp(r'\s+'))
        .map((t) => t.replaceAll(RegExp(r'^[.\-]+|[.\-]+$'), ''))
        .where((t) => t.isNotEmpty)
        .toList();
    // "d a p" (letters spelled out) -> "dap"
    final merged = <String>[];
    var i = 0;
    while (i < raw.length) {
      if (RegExp(r'^[a-z]$').hasMatch(raw[i])) {
        var j = i;
        final sb = StringBuffer();
        while (j < raw.length && RegExp(r'^[a-z]$').hasMatch(raw[j])) {
          sb.write(raw[j]);
          j++;
        }
        if (j - i >= 2) {
          merged.add(sb.toString());
        } else {
          merged.add(raw[i]);
        }
        i = j;
      } else {
        merged.add(raw[i]);
        i++;
      }
    }
    return merged;
  }
}

class _Group {
  _Group(this.start, this.end, this.value);
  final int start;
  final int end;
  final double value;
}

/// Hindi / Hinglish shop command -> [VoiceDraft]. Pure Dart, no network, no model.
/// Rules: never guess silently. Anything unclear goes to draft.uncertain / draft.missing.
class CommandParser {
  CommandParser(this.vocab);
  final VoiceVocabulary vocab;

  static const double autoAccept = 0.9;
  static const double margin = 0.1;

  VoiceDraft parse(String transcript) {
    final draft = VoiceDraft(transcript: transcript);
    final toks = Tokenizer.tokens(transcript);
    final n = toks.length;
    final used = List<bool>.filled(n, false);
    if (n == 0) {
      draft.missing.addAll([DraftField.product, DraftField.quantity]);
      draft.typeOptions = _commonTypes;
      draft.notes.add('Nothing was heard');
      return draft;
    }

    bool isNumTok(int i) {
      final t = toks[i];
      if (Numbers.isDigits(t)) return true;
      if (!Numbers.isNumberWord(t)) return false;
      if (Numbers.isAmbiguousWord(t)) {
        if (i + 1 >= n) return false;
        final nx = toks[i + 1];
        return Lexicon.unitOf(nx) != null ||
            Lexicon.currency.contains(nx) ||
            Numbers.isMultiplier(nx);
      }
      return true;
    }

    // ---------------------------------------------------------------- number groups
    final groups = <_Group>[];
    var i = 0;
    while (i < n) {
      if (!isNumTok(i)) {
        i++;
        continue;
      }
      var j = i;
      while (j + 1 < n && isNumTok(j + 1)) {
        final curTok = toks[j];
        final nxTok = toks[j + 1];
        final bothWords = !Numbers.isDigits(curTok) && !Numbers.isDigits(nxTok);
        final nextIsMult = Numbers.isMultiplier(nxTok);
        if (bothWords || nextIsMult || Numbers.isHalfPrefix(curTok)) {
          j++;
        } else {
          break;
        }
      }
      final v = Numbers.value(toks.sublist(i, j + 1));
      if (v != null) groups.add(_Group(i, j, v));
      i = j + 1;
    }

    final totalWord = toks.any(Lexicon.totalWords.contains);

    // ---------------------------------------------------------------- money
    final moneyGroups = <_Group>[];
    int? moneyAmountPaise;
    String? moneyUnit;
    for (final g in groups) {
      final after = g.end + 1;
      final currencyAfter = after < n && !used[after] && Lexicon.currency.contains(toks[after]);
      final currencyBefore =
          g.start - 1 >= 0 && !used[g.start - 1] && Lexicon.currency.contains(toks[g.start - 1]);
      if (!currencyAfter && !currencyBefore) continue;
      moneyGroups.add(g);
      for (var k = g.start; k <= g.end; k++) {
        used[k] = true;
      }
      var cursor = g.end + 1;
      if (currencyAfter) {
        used[after] = true;
        cursor = after + 1;
      } else {
        used[g.start - 1] = true;
      }
      // optional "per"/"ka"/"ek" then a unit -> rate per that unit
      var k = cursor;
      final skipped = <int>[];
      while (k < n && !used[k] && Lexicon.perWords.contains(toks[k]) && Lexicon.unitOf(toks[k]) == null) {
        skipped.add(k);
        k++;
      }
      if (k < n && !used[k] && Lexicon.unitOf(toks[k]) != null) {
        for (final s in skipped) {
          used[s] = true;
        }
        used[k] = true;
        if (moneyAmountPaise == null) moneyUnit = Lexicon.unitOf(toks[k]);
      }
      moneyAmountPaise ??= (g.value * 100).round();
    }

    // ---------------------------------------------------------------- quantity
    _Group? qtyGroup;
    String? qtyUnit;
    var unitGroups = 0;
    for (final g in groups) {
      if (moneyGroups.contains(g)) continue;
      final after = g.end + 1;
      if (after < n && !used[after] && Lexicon.unitOf(toks[after]) != null) {
        unitGroups++;
        if (qtyGroup == null || qtyUnit == null) {
          qtyGroup = g;
          qtyUnit = Lexicon.unitOf(toks[after]);
          for (var k = g.start; k <= g.end + 1; k++) {
            used[k] = true;
          }
        }
      }
    }
    if (qtyGroup == null) {
      for (final g in groups) {
        if (moneyGroups.contains(g)) continue;
        qtyGroup = g;
        for (var k = g.start; k <= g.end; k++) {
          used[k] = true;
        }
        break;
      }
    }
    if (qtyGroup != null) {
      draft.qtyMilli = (qtyGroup.value * 1000).round();
      draft.spokenUnit = qtyUnit;
      if (draft.qtyMilli! <= 0) {
        draft.qtyMilli = null;
        draft.missing.add(DraftField.quantity);
        draft.notes.add('Quantity must be more than zero');
      }
    } else {
      draft.missing.add(DraftField.quantity);
    }
    if (unitGroups > 1) {
      draft.uncertain.add(DraftField.quantity);
      draft.notes.add('More than one quantity was heard - check the quantity');
    }
    if (moneyAmountPaise != null) {
      draft.rateAmountPaise = moneyAmountPaise;
      draft.rateUnit = moneyUnit;
      draft.amountIsTotal = (moneyUnit == null && totalWord) ? true : null;
    }
    // any remaining unit words (e.g. a stray "bora") are not part of a name
    for (var k = 0; k < n; k++) {
      if (!used[k] && Lexicon.unitOf(toks[k]) != null) used[k] = true;
    }

    // ---------------------------------------------------------------- payment mode
    for (var k = 0; k < n; k++) {
      final t = toks[k];
      if (Lexicon.creditWords.contains(t)) {
        draft.credit = true;
        used[k] = true;
      } else if (Lexicon.cashWords.contains(t)) {
        draft.payMode ??= PayMode.cash;
        used[k] = true;
      } else if (Lexicon.upiWords.contains(t)) {
        draft.payMode ??= PayMode.upi;
        used[k] = true;
      } else if (Lexicon.cardWords.contains(t)) {
        draft.payMode ??= PayMode.card;
        used[k] = true;
      }
    }
    if (draft.credit) draft.payMode = null;

    // ---------------------------------------------------------------- intent
    bool any(bool Function(String) f) => toks.any(f);
    final hasWapas = any(Lexicon.isWapas);
    final arrived = any(Lexicon.isArrived);
    final sentBack = any(Lexicon.isSentBack);

    if (hasWapas) {
      if (arrived && !sentBack) {
        draft.type = TxnType.saleReturn;
      } else if (sentBack && !arrived) {
        draft.type = TxnType.purchaseReturn;
      } else {
        draft.typeOptions = [TxnType.saleReturn, TxnType.purchaseReturn];
        draft.notes.add('Return: from a customer or back to a supplier?');
      }
    } else if (any(Lexicon.isDamage)) {
      draft.type = TxnType.damage;
    } else if (any(Lexicon.isExpired)) {
      draft.type = TxnType.expired;
    } else if (any(Lexicon.isOpening)) {
      draft.type = TxnType.opening;
    } else if (any(Lexicon.isAdjust)) {
      final inc = any(Lexicon.isIncrease);
      final dec = any(Lexicon.isDecrease);
      if (inc && !dec) {
        draft.type = TxnType.adjustIn;
      } else if (dec && !inc) {
        draft.type = TxnType.adjustOut;
      } else {
        draft.typeOptions = [TxnType.adjustIn, TxnType.adjustOut];
        draft.notes.add('Stock adjustment: should stock go up or down?');
      }
    } else if (any(Lexicon.isPurchase) && !any(Lexicon.isSale)) {
      draft.type = TxnType.purchase;
    } else if (any(Lexicon.isSale) && !any(Lexicon.isPurchase)) {
      draft.type = TxnType.sale;
    } else if (arrived) {
      draft.type = TxnType.purchase;
      draft.uncertain.add(DraftField.type);
      draft.notes.add('Heard "aaya" (arrived) - treated as a purchase, please check');
    }
    if (draft.type == null && draft.typeOptions.isEmpty) {
      draft.typeOptions = _commonTypes;
      draft.notes.add('Could not tell if this is a sale, purchase or return');
    }
    for (var k = 0; k < n; k++) {
      if (Lexicon.isIntentWord(toks[k])) used[k] = true;
    }

    // ---------------------------------------------------------------- party (X ko / X se)
    final kind = draft.type?.partyKind;
    bool freeWord(int k) => !used[k] && !Numbers.isDigits(toks[k]) && !Lexicon.isNoise(toks[k]) && !Numbers.isNumberWord(toks[k]);

    for (var p = 0; p < n && draft.partyId == null && draft.spokenPartyName == null; p++) {
      final t = toks[p];
      if (used[p] || (t != 'ko' && t != 'se' && t != Deva.normalizeToken('को') && t != Deva.normalizeToken('से'))) {
        continue;
      }
      final span = <int>[];
      var k = p - 1;
      while (k >= 0 && span.length < 3 && (freeWord(k) || Lexicon.honorifics.contains(toks[k]))) {
        if (!Lexicon.honorifics.contains(toks[k])) span.add(k);
        k--;
      }
      if (span.isEmpty) continue;
      span.sort();
      final words = [for (final s in span) toks[s]];
      final norm = Deva.compareKey(words.join());
      final phon = Phonetics.key(words.join(' '));
      final partyMatches = _matchParties(kind, norm, phon);
      final prodMatches = vocab.productIndex.lookup(norm, phon);
      final partyBest = partyMatches.isEmpty ? 0.0 : partyMatches.first.score;
      final prodBest = prodMatches.isEmpty ? 0.0 : prodMatches.first.score;
      if (partyBest >= 0.7 && partyBest >= prodBest) {
        _assignParty(draft, partyMatches);
      } else if (prodBest >= 0.7) {
        continue; // that was a product, not a person
      } else {
        draft.spokenPartyName = words.join(' ');
        draft.uncertain.add(DraftField.party);
        draft.notes.add('"${draft.spokenPartyName}" is not in your customer/supplier list');
      }
      for (final s in span) {
        used[s] = true;
      }
      used[p] = true;
      for (var h = p - 1; h >= 0 && Lexicon.honorifics.contains(toks[h]); h--) {
        used[h] = true;
      }
    }

    // ---------------------------------------------------------------- product
    final runs = <List<int>>[];
    var cur = <int>[];
    for (var k = 0; k < n; k++) {
      if (freeWord(k)) {
        cur.add(k);
      } else if (cur.isNotEmpty) {
        runs.add(cur);
        cur = <int>[];
      }
    }
    if (cur.isNotEmpty) runs.add(cur);

    AliasMatch<VocabProduct>? best;
    List<int>? bestSpan;
    final allSuggestions = <String, AliasMatch<VocabProduct>>{};
    for (final run in runs) {
      for (var a = 0; a < run.length; a++) {
        for (var len = 1; len <= 4 && a + len <= run.length; len++) {
          final span = run.sublist(a, a + len);
          final words = [for (final s in span) toks[s]];
          final norm = Deva.compareKey(words.join());
          final phon = Phonetics.key(words.join(' '));
          final ms = vocab.productIndex.lookup(norm, phon);
          for (final m in ms) {
            final prev = allSuggestions[m.item.id];
            if (prev == null || m.score > prev.score) allSuggestions[m.item.id] = m;
          }
          if (ms.isNotEmpty) {
            final top = ms.first;
            if (best == null ||
                top.score > best.score ||
                (top.score == best.score && span.length > (bestSpan?.length ?? 0))) {
              best = top;
              bestSpan = span;
            }
          }
        }
      }
    }

    VocabProduct? product;
    if (best != null) {
      final sorted = allSuggestions.values.toList()..sort((a, b) => b.score.compareTo(a.score));
      draft.productSuggestions = [
        for (final m in sorted.take(4)) Suggestion(m.item.id, m.item.name, m.score)
      ];
      final second = sorted.length > 1 ? sorted[1].score : 0.0;
      final confident = best.score >= autoAccept && (best.score - second) >= margin - 1e-9;
      draft.productId = best.item.id;
      draft.productName = best.item.name;
      product = best.item;
      if (!confident) {
        draft.uncertain.add(DraftField.product);
        draft.notes.add(best.score >= autoAccept
            ? 'More than one product matches - pick the right one'
            : 'Product matched by similar sound - please check');
      }
      for (final s in bestSpan!) {
        used[s] = true;
      }
    } else {
      draft.missing.add(DraftField.product);
    }

    // a leftover name that matches a person (e.g. "Ramesh 5 bag becha")
    if (draft.partyId == null && draft.spokenPartyName == null) {
      for (var k = 0; k < n; k++) {
        if (!freeWord(k)) continue;
        final w = toks[k];
        final ms = _matchParties(kind, Deva.compareKey(w), Phonetics.key(w));
        if (ms.isNotEmpty && ms.first.score >= autoAccept) {
          _assignParty(draft, ms);
          used[k] = true;
          break;
        }
      }
    }

    // direction of a return from the kind of party that was named
    if (draft.type == null && draft.typeOptions.length == 2 && draft.partyKind != null) {
      if (draft.typeOptions.contains(TxnType.saleReturn) && draft.partyKind == PartyKind.customer) {
        draft.type = TxnType.saleReturn;
        draft.typeOptions = [];
      } else if (draft.typeOptions.contains(TxnType.purchaseReturn) && draft.partyKind == PartyKind.supplier) {
        draft.type = TxnType.purchaseReturn;
        draft.typeOptions = [];
      }
    }

    // ---------------------------------------------------------------- resolve unit / rate
    if (product != null) {
      final res = DraftResolver.resolve(
        draft: draft,
        units: product.units,
        baseUnit: product.baseUnit,
        needsRate: _needsRate(draft),
      );
      draft.unitName = res.unit.name;
      draft.unitFactorMilli = res.unit.factorMilli;
      draft.ratePaise = res.ratePaise;
      draft.ambiguousAmountPaise = res.ambiguousAmountPaise;
      draft.uncertain.addAll(res.uncertain);
      draft.notes.addAll(res.notes);
    }
    final needsRate = _needsRate(draft);
    if (needsRate && draft.ratePaise == null) {
      draft.missing.add(DraftField.rate);
    }
    if (draft.type == null) draft.missing.add(DraftField.type);

    // credit needs a customer / supplier
    if (draft.credit && draft.partyId == null && (draft.type?.isMoney ?? false)) {
      draft.missing.add(DraftField.party);
      draft.notes.add('Credit (udhar) needs a name - who is it for?');
    }
    return draft;
  }

  static bool _needsRate(VoiceDraft d) {
    if (d.type != null) return d.type!.needsRate;
    return d.typeOptions.isEmpty || d.typeOptions.any((t) => t.needsRate);
  }

  static const List<TxnType> _commonTypes = [
    TxnType.sale,
    TxnType.purchase,
    TxnType.saleReturn,
    TxnType.purchaseReturn,
    TxnType.adjustIn,
    TxnType.adjustOut,
    TxnType.damage,
  ];

  List<AliasMatch<VocabParty>> _matchParties(PartyKind? kind, String norm, String phon) {
    final out = <AliasMatch<VocabParty>>[];
    if (kind == null || kind == PartyKind.customer) {
      out.addAll(vocab.customerIndex.lookup(norm, phon));
    }
    if (kind == null || kind == PartyKind.supplier) {
      out.addAll(vocab.supplierIndex.lookup(norm, phon));
    }
    out.sort((a, b) => b.score.compareTo(a.score));
    return out;
  }

  void _assignParty(VoiceDraft d, List<AliasMatch<VocabParty>> ms) {
    final top = ms.first;
    d.partyId = top.item.id;
    d.partyKind = top.item.kind;
    d.spokenPartyName = top.item.name;
    d.partySuggestions = [
      for (final m in ms.take(3)) Suggestion(m.item.id, m.item.name, m.score, partyKind: m.item.kind)
    ];
    final second = ms.length > 1 ? ms[1].score : 0.0;
    if (top.score < autoAccept || (top.score - second) < margin - 1e-9) {
      d.uncertain.add(DraftField.party);
      d.notes.add('Name "${top.item.name}" matched by sound - please check');
    }
  }
}

/// Helper used by tests and the voice screen to describe a draft in one line.
String describeDraft(VoiceDraft d) {
  final qty = d.qtyMilli == null ? '?' : (d.qtyMilli! / 1000).toString();
  return '${d.type?.code ?? '?'} | ${d.productName ?? '?'} | $qty ${d.unitName ?? d.spokenUnit ?? ''} | '
      'rate ${d.ratePaise ?? d.ambiguousAmountPaise ?? '?'}';
}

// Re-export for convenience in callers that only import the parser.
typedef UnitList = List<UnitOption>;
