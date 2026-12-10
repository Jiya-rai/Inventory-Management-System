import '../../domain/enums.dart';
import 'command_parser.dart';
import 'voice_draft.dart';
import 'vocabulary.dart';

/// Parses a single utterance containing multiple item clauses, for example:
/// "Ramesh ko 2 bag Urea 300 rupaye bag aur 3 kg DAP 50 rupaye kg becha".
/// The deterministic single-line parser remains the source of truth for each
/// clause; this class only carries the common transaction/party context across
/// clauses. A malformed clause is preserved as an editable line, never silently
/// dropped or merged into a different product.
class MultiLineCommandParser {
  MultiLineCommandParser(this.vocabulary);

  final VoiceVocabulary vocabulary;

  static final RegExp _splitter = RegExp(
    r'(?:\s*;\s*|\s*\n\s*|\s+\band\b\s+|\s+\baur\b\s+|\s+और\s+|\s+तथा\s+|\s+\bplus\b\s+)',
    caseSensitive: false,
  );

  VoiceDraft parse(String transcript) {
    final singleParser = CommandParser(vocabulary);
    final clauses = transcript
        .split(_splitter)
        .map((part) => part.trim())
        .where((part) => part.isNotEmpty)
        .toList();
    if (clauses.length < 2) return singleParser.parse(transcript);

    // The full utterance is best at identifying a shared party and payment mode,
    // while individual clauses preserve their own item quantity and rate.
    final overall = singleParser.parse(transcript);
    final perClause = <VoiceDraft>[];
    for (final clause in clauses) {
      var parsed = singleParser.parse(clause);
      final inheritedType = overall.type ?? _firstKnownType(perClause);
      if (parsed.type == null && inheritedType != null) {
        parsed = singleParser.parse('$clause ${_intentWord(inheritedType)}');
      }
      perClause.add(parsed);
    }

    final knownTypes = perClause.map((d) => d.type).whereType<TxnType>().toSet();
    final type = overall.type ?? (knownTypes.length == 1 ? knownTypes.single : null);
    if (knownTypes.length > 1 ||
        (overall.type != null && knownTypes.any((t) => t != overall.type))) {
      // Mixed/ambiguous transaction types cannot safely share one invoice.
      overall.notes.add('This sentence appears to contain different transaction types. Split it into separate commands.');
      return overall;
    }

    final resolvedParties = <String, PartyKind>{};
    for (final d in perClause) {
      if (d.partyId != null && d.partyKind != null) {
        resolvedParties[d.partyId!] = d.partyKind!;
      }
    }
    if (overall.partyId != null && overall.partyKind != null) {
      resolvedParties[overall.partyId!] = overall.partyKind!;
    }

    if (resolvedParties.length > 1) {
      overall.notes.add('One bill can have only one customer or supplier. Split the commands by party.');
      overall.missing.add(DraftField.party);
      overall.partyId = null;
      overall.spokenPartyName = null;
      return overall;
    }

    if (overall.partyId == null && resolvedParties.isNotEmpty) {
      overall.partyId = resolvedParties.keys.first;
      overall.partyKind = resolvedParties.values.first;
      final partyDraft = perClause.firstWhere(
        (d) => d.partyId == overall.partyId,
        orElse: () => overall,
      );
      overall.spokenPartyName = partyDraft.spokenPartyName;
      overall.partySuggestions = [...partyDraft.partySuggestions];
    }

    final lineDrafts = <VoiceDraftLine>[];
    for (var i = 0; i < perClause.length; i++) {
      final d = perClause[i];
      if (d.type != null && d.type != type) {
        overall.notes.add('Item ${i + 1} sounds like a different transaction type; check it before saving.');
      }
      final line = VoiceDraftLine.fromDraft(d);
      if (line.productId == null && line.productSuggestions.isEmpty) {
        line.missing.add(DraftField.product);
        line.notes.add('Could not identify this product. Select it manually.');
      }
      if (line.qtyMilli == null || line.qtyMilli! <= 0) {
        line.missing.add(DraftField.quantity);
      }
      if (type?.needsRate == true && line.ratePaise == null) {
        line.missing.add(DraftField.rate);
      }
      lineDrafts.add(line);
    }

    // Activate multi-line mode when at least two clauses independently resolve
    // to a product. This also preserves repeated products on separate lines and
    // permits the user to choose the transaction type after speaking.
    final recognizedLines = perClause.where((d) => d.productId != null).length;
    final quantityClauses = perClause.where((d) => d.qtyMilli != null && d.qtyMilli! > 0).length;
    final hasMultipleItemClauses = recognizedLines >= 2 ||
        (recognizedLines >= 1 && quantityClauses >= 2);
    if (!hasMultipleItemClauses) return overall;

    overall.transcript = transcript;
    overall.type = type;
    if (type != null) overall.typeOptions = [];
    overall.lines = lineDrafts;
    overall.missing.remove(DraftField.product);
    overall.missing.remove(DraftField.quantity);
    overall.missing.remove(DraftField.rate);
    overall.missing.addAll(lineDrafts.expand((line) => line.missing));
    overall.uncertain.remove(DraftField.product);
    overall.uncertain.remove(DraftField.quantity);
    overall.uncertain.remove(DraftField.rate);
    overall.uncertain.addAll(lineDrafts.expand((line) => line.uncertain));
    overall.notes
      ..removeWhere((note) => note.startsWith('More than one quantity was heard'))
      ..addAll([
        type == null
          ? 'Understood ${lineDrafts.length} product lines. Choose sale, purchase or another entry type, then verify each line.'
          : 'Understood ${lineDrafts.length} product lines. Check each product, quantity, unit and rate before saving.',
      ]);

    // Mirror line 1 for older confirmation/status code that still reads the
    // single-line compatibility fields.
    final first = lineDrafts.first;
    overall.productId = first.productId;
    overall.productName = first.productName;
    overall.productSuggestions = [...first.productSuggestions];
    overall.qtyMilli = first.qtyMilli;
    overall.spokenUnit = first.spokenUnit;
    overall.rateAmountPaise = first.rateAmountPaise;
    overall.rateUnit = first.rateUnit;
    overall.amountIsTotal = first.amountIsTotal;
    overall.unitName = first.unitName;
    overall.unitFactorMilli = first.unitFactorMilli;
    overall.ratePaise = first.ratePaise;
    overall.ambiguousAmountPaise = first.ambiguousAmountPaise;
    return overall;
  }

  TxnType? _firstKnownType(List<VoiceDraft> drafts) {
    for (final draft in drafts) {
      if (draft.type != null) return draft.type;
    }
    return null;
  }

  String _intentWord(TxnType type) => switch (type) {
        TxnType.sale => 'becha',
        TxnType.purchase => 'kharida',
        TxnType.saleReturn => 'wapas aaya',
        TxnType.purchaseReturn => 'wapas bheja',
        TxnType.adjustIn => 'stock add',
        TxnType.adjustOut => 'stock reduce',
        TxnType.damage => 'damage',
        TxnType.expired => 'expired',
        TxnType.opening => 'opening stock',
      };
}
