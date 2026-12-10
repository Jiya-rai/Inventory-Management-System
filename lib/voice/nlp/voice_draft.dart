import '../../domain/enums.dart';
import '../../domain/models.dart';

class Suggestion {
  const Suggestion(this.id, this.name, this.score, {this.partyKind});
  final String id;
  final String name;

  /// Deterministic text-match score (1.0 exact, 0.92 same sound, 0.8/0.7 near).
  /// This is NOT a model confidence and is never shown as a percentage.
  final double score;

  /// Present only for customer/supplier suggestions. Product suggestions leave it null.
  final PartyKind? partyKind;
}

/// One product line understood from a spoken transaction. Every line keeps its
/// own parsed fields so a multi-product utterance cannot accidentally reuse the
/// first product's quantity or price for later products.
class VoiceDraftLine {
  VoiceDraftLine({
    this.productId,
    this.productName,
    List<Suggestion>? productSuggestions,
    this.qtyMilli,
    this.spokenUnit,
    this.rateAmountPaise,
    this.rateUnit,
    this.amountIsTotal,
    this.unitName,
    this.unitFactorMilli = 1000,
    this.ratePaise,
    this.ambiguousAmountPaise,
    Set<DraftField>? missing,
    Set<DraftField>? uncertain,
    List<String>? notes,
  })  : productSuggestions = productSuggestions ?? [],
        missing = missing ?? {},
        uncertain = uncertain ?? {},
        notes = notes ?? [];

  String? productId;
  String? productName;
  List<Suggestion> productSuggestions;
  int? qtyMilli;
  String? spokenUnit;
  int? rateAmountPaise;
  String? rateUnit;
  bool? amountIsTotal;
  String? unitName;
  int unitFactorMilli;
  int? ratePaise;
  int? ambiguousAmountPaise;
  final Set<DraftField> missing;
  final Set<DraftField> uncertain;
  final List<String> notes;

  factory VoiceDraftLine.fromDraft(VoiceDraft draft) => VoiceDraftLine(
        productId: draft.productId,
        productName: draft.productName,
        productSuggestions: [...draft.productSuggestions],
        qtyMilli: draft.qtyMilli,
        spokenUnit: draft.spokenUnit,
        rateAmountPaise: draft.rateAmountPaise,
        rateUnit: draft.rateUnit,
        amountIsTotal: draft.amountIsTotal,
        unitName: draft.unitName,
        unitFactorMilli: draft.unitFactorMilli,
        ratePaise: draft.ratePaise,
        ambiguousAmountPaise: draft.ambiguousAmountPaise,
        missing: {...draft.missing.where((f) => f != DraftField.type && f != DraftField.party)},
        uncertain: {...draft.uncertain.where((f) => f != DraftField.type && f != DraftField.party)},
        notes: [...draft.notes],
      );

  /// Rehydrate the line's own speech fields for DraftResolver when the user
  /// changes the product in the confirmation screen.
  VoiceDraft toDraft({required String transcript, required TxnType? type}) {
    final draft = VoiceDraft(transcript: transcript);
    draft.type = type;
    draft.productId = productId;
    draft.productName = productName;
    draft.productSuggestions = [...productSuggestions];
    draft.qtyMilli = qtyMilli;
    draft.spokenUnit = spokenUnit;
    draft.rateAmountPaise = rateAmountPaise;
    draft.rateUnit = rateUnit;
    draft.amountIsTotal = amountIsTotal;
    draft.unitName = unitName;
    draft.unitFactorMilli = unitFactorMilli;
    draft.ratePaise = ratePaise;
    draft.ambiguousAmountPaise = ambiguousAmountPaise;
    draft.missing.addAll(missing);
    draft.uncertain.addAll(uncertain);
    draft.notes.addAll(notes);
    return draft;
  }
}

/// What the parser understood. It is only a DRAFT: nothing is saved until the user
/// confirms every field on the confirmation screen.
class VoiceDraft {
  VoiceDraft({required this.transcript});

  String transcript;

  TxnType? type;
  List<TxnType> typeOptions = [];

  // Legacy/single-line fields retained for parser and caller compatibility.
  // Multi-line commands populate [lines], with these mirroring line 1.
  String? productId;
  String? productName;
  List<Suggestion> productSuggestions = [];
  int? qtyMilli;
  String? spokenUnit;
  int? rateAmountPaise;
  String? rateUnit;
  bool? amountIsTotal;
  String? unitName;
  int unitFactorMilli = 1000;
  int? ratePaise;
  int? ambiguousAmountPaise;

  /// Product lines from one spoken bill/purchase. Empty means legacy single line.
  List<VoiceDraftLine> lines = [];

  String? partyId;
  PartyKind? partyKind;
  String? spokenPartyName;
  List<Suggestion> partySuggestions = [];

  PayMode? payMode;
  bool credit = false;

  final Set<DraftField> missing = {};
  final Set<DraftField> uncertain = {};
  final List<String> notes = [];

  /// Set when the same sentence was already saved a moment ago.
  bool possibleDuplicate = false;

  bool get hasBlocking => type == null || missing.isNotEmpty;
}

class ResolvedLine {
  ResolvedLine({
    required this.unit,
    this.ratePaise,
    this.ambiguousAmountPaise,
    Set<DraftField>? uncertain,
    List<String>? notes,
  })  : uncertain = uncertain ?? {},
        notes = notes ?? [];

  final UnitOption unit;
  final int? ratePaise;
  final int? ambiguousAmountPaise;
  final Set<DraftField> uncertain;
  final List<String> notes;
}
