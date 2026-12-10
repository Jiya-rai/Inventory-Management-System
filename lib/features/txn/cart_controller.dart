import 'package:flutter/foundation.dart';

import '../../application/transaction_engine.dart';
import '../../core/utils/ids.dart';
import '../../data/repositories/settings_repository.dart';
import '../../domain/enums.dart';
import '../../domain/models.dart';
import '../../voice/nlp/voice_draft.dart';
import '../../voice/nlp/draft_resolver.dart';

class CartLine {
  CartLine({
    required this.id,
    this.productId,
    this.productName = '',
    this.baseUnit = 'kg',
    List<UnitOption>? units,
    UnitOption? unit,
    this.qtyMilli = 1000,
    this.ratePaise,
    this.gstBps = 0,
    this.batchNo,
    this.batchId,
    this.expiry,
    this.ambiguousAmountPaise,
    Set<DraftField>? flags,
    List<Suggestion>? productSuggestions,
    this.voiceDraft,
  })  : units = units ?? [],
        unit = unit ?? const UnitOption(name: 'kg', factorMilli: 1000),
        flags = flags ?? {},
        productSuggestions = productSuggestions ?? [];

  final String id;
  String? productId;
  String productName;
  String baseUnit;
  List<UnitOption> units;
  UnitOption unit;
  int qtyMilli;
  int? ratePaise;
  int gstBps;
  String? batchNo;
  String? batchId;
  DateTime? expiry;

  /// Amount heard from voice without "per unit"/"total": user must choose.
  int? ambiguousAmountPaise;
  Set<DraftField> flags;
  List<Suggestion> productSuggestions;
  VoiceDraftLine? voiceDraft;

  bool get hasProduct => productId != null;
  int get grossPaise => ratePaise == null ? 0 : TxnMath.gross(qtyMilli, ratePaise!);
}

class CartController extends ChangeNotifier {
  CartController({this.type});

  TxnType? type;
  String uuid = newId();
  final List<CartLine> lines = [];
  String? partyId;
  String? partyName;
  PartyKind? partyKind;
  int discountPaise = 0;

  /// null = follow the bill total (paid in full)
  int? paidPaise;
  PayMode payMode = PayMode.cash;
  String? note;
  String? transcript;
  final Set<DraftField> flags = {};
  final List<String> notes = [];
  List<TxnType> typeOptions = [];
  List<Suggestion> productSuggestions = [];
  List<Suggestion> partySuggestions = [];
  bool possibleDuplicate = false;
  bool acknowledged = false;

  bool get hasFlags =>
      flags.isNotEmpty || possibleDuplicate || lines.any((l) => l.flags.isNotEmpty);

  void touch() => notifyListeners();

  void setType(TxnType t) {
    type = t;
    // A voice draft may identify a party before the operator chooses sale vs.
    // purchase. Never keep a supplier selected on a customer transaction (or
    // vice versa) merely because the previous type was still null.
    if (partyKind != null && partyKind != t.partyKind) {
      partyId = null;
      partyName = null;
      partyKind = null;
      partySuggestions = partySuggestions
          .where((suggestion) => suggestion.partyKind == t.partyKind)
          .toList();
    }
    flags.remove(DraftField.type);
    typeOptions = [];
    paidPaise = null;
    notifyListeners();
  }

  void setParty(String? id, String? name, {PartyKind? kind}) {
    final changed = partyId != id;
    partyId = id;
    partyName = name;
    partyKind = id == null ? null : kind;
    partySuggestions = [];
    if (changed && (type == TxnType.purchaseReturn || type == TxnType.saleReturn)) {
      for (final line in lines) {
        line.batchId = null;
        line.batchNo = null;
      }
    }
    flags.remove(DraftField.party);
    notifyListeners();
  }

  /// Adds a product; the same product + unit just increases the quantity.
  CartLine addProduct({
    required ProductRow product,
    required List<UnitOption> units,
    required int? ratePaise,
    UnitOption? unit,
  }) {
    final u = unit ?? units.firstWhere((x) => x.isDefault, orElse: () => units.first);
    for (final l in lines) {
      if (type != TxnType.purchaseReturn && l.productId == product.id && l.unit.name == u.name && l.batchNo == null && l.expiry == null) {
        l.qtyMilli += 1000;
        notifyListeners();
        return l;
      }
    }
    final line = CartLine(
      id: newId(),
      productId: product.id,
      productName: product.name,
      baseUnit: product.baseUnit,
      units: units,
      unit: u,
      qtyMilli: 1000,
      ratePaise: (ratePaise == null || ratePaise <= 0) ? null : ratePaise,
      gstBps: product.gstBps,
    );
    lines.add(line);
    notifyListeners();
    return line;
  }

  void removeLine(String id) {
    lines.removeWhere((l) => l.id == id);
    if (lines.isEmpty) paidPaise = null;
    notifyListeners();
  }

  void reset() {
    uuid = newId();
    lines.clear();
    partyId = null;
    partyName = null;
    partyKind = null;
    discountPaise = 0;
    paidPaise = null;
    note = null;
    transcript = null;
    flags.clear();
    notes.clear();
    typeOptions = [];
    productSuggestions = [];
    partySuggestions = [];
    possibleDuplicate = false;
    acknowledged = false;
    notifyListeners();
  }

  /// Pre-fills the cart from a voice draft. Multi-line speech remains line-aware:
  /// each product keeps its own quantity/rate and is independently editable.
  /// Nothing is saved here; the TransactionEngine is called only by the final
  /// explicit confirmation button.
  void loadDraft(
    VoiceDraft d, {
    ProductRow? product,
    List<UnitOption> units = const [],
    Map<String, ProductRow> productsById = const {},
    Map<String, List<UnitOption>> unitsByProduct = const {},
  }) {
    type = d.type;
    typeOptions = d.typeOptions;
    transcript = d.transcript;
    notes
      ..clear()
      ..addAll(d.notes);
    productSuggestions = d.productSuggestions;
    partySuggestions = d.partySuggestions;
    possibleDuplicate = d.possibleDuplicate;
    flags
      ..clear()
      ..addAll(d.uncertain.where((f) => f == DraftField.type || f == DraftField.party));
    if (d.type == null) flags.add(DraftField.type);
    partyKind = d.partyKind;
    if (d.partyId != null) {
      partyId = d.partyId;
      partyName = d.spokenPartyName;
    } else if (d.spokenPartyName != null) {
      partyName = d.spokenPartyName;
      notes.add('Heard name: ${d.spokenPartyName}');
      flags.add(DraftField.party);
    }
    if (d.credit) {
      paidPaise = 0;
    } else if (d.payMode != null) {
      payMode = d.payMode!;
    }

    final sourceLines = d.lines.isNotEmpty
        ? d.lines
        : <VoiceDraftLine>[VoiceDraftLine.fromDraft(d)];
    for (final voiceLine in sourceLines) {
      final row = voiceLine.productId == product?.id
          ? product
          : productsById[voiceLine.productId];
      final lineUnits = row == null
          ? <UnitOption>[]
          : (unitsByProduct[row.id] ?? (row.id == product?.id ? units : const <UnitOption>[]));
      final lineDraft = voiceLine.toDraft(transcript: d.transcript, type: d.type);
      final fallback = lineUnits.isNotEmpty
          ? lineUnits.firstWhere((u) => u.isDefault, orElse: () => lineUnits.first)
          : const UnitOption(name: 'kg', factorMilli: 1000);
      final resolved = row != null && lineUnits.isNotEmpty
          ? DraftResolver.resolve(
              draft: lineDraft,
              units: lineUnits,
              baseUnit: row.baseUnit,
              needsRate: d.type?.needsRate ?? true,
            )
          : null;
      final chosenUnit = resolved?.unit ?? fallback;
      final lineFlags = <DraftField>{...voiceLine.missing, ...voiceLine.uncertain};
      if (resolved != null) lineFlags.addAll(resolved.uncertain);
      if (row == null) lineFlags.add(DraftField.product);
      lines.add(CartLine(
        id: newId(),
        productId: row?.id,
        productName: row?.name ?? voiceLine.productName ?? '',
        baseUnit: row?.baseUnit ?? 'kg',
        units: lineUnits,
        unit: chosenUnit,
        qtyMilli: voiceLine.qtyMilli ?? 0,
        ratePaise: resolved?.ratePaise ?? voiceLine.ratePaise,
        gstBps: row?.gstBps ?? 0,
        ambiguousAmountPaise: resolved?.ambiguousAmountPaise ?? voiceLine.ambiguousAmountPaise,
        flags: lineFlags,
        productSuggestions: [...voiceLine.productSuggestions],
        voiceDraft: voiceLine,
      ));
    }
    acknowledged = false;
    notifyListeners();
  }

  // ------------------------------------------------------------------ math
  Totals totals(AppSettings s) => TxnMath.compute(
        lines: [for (final l in lines) MathLine(l.qtyMilli, l.ratePaise ?? 0, l.gstBps)],
        discountPaise: discountPaise,
        pricesIncludeGst: s.pricesIncludeGst,
        gstEnabled: s.gstEnabled,
      );

  int effectivePaid(int total) {
    final p = paidPaise ?? total;
    return p < 0 ? 0 : (p > total ? total : p);
  }

  /// Message keys (see AppStrings) for everything that blocks saving. Empty = ready.
  List<String> problems(AppSettings s) {
    final out = <String>[];
    final t = type;
    if (t == null) {
      out.add('err_type');
      return out;
    }
    if (lines.isEmpty) out.add('err_no_items');
    for (final l in lines) {
      if (!l.hasProduct) {
        out.add('err_product');
        break;
      }
    }
    if (lines.any((l) => l.qtyMilli <= 0)) out.add('err_qty');
    if ((t == TxnType.purchaseReturn || t == TxnType.saleReturn) &&
        lines.any((l) => l.batchId == null)) {
      out.add('err_return_lot_required');
    }
    if (t == TxnType.purchaseReturn && partyId == null) out.add('err_party_supplier');
    if (t == TxnType.saleReturn && partyId == null) out.add('err_party_credit');
    if (t.isMoney && lines.any((l) => (l.ratePaise ?? 0) <= 0)) out.add('err_rate');
    if (out.isNotEmpty) return out;
    final totals = this.totals(s);
    if (discountPaise > totals.subtotal) out.add('err_discount');
    if (t.isMoney && effectivePaid(totals.total) < totals.total && partyId == null) {
      out.add(t.partyKind == PartyKind.supplier ? 'err_party_supplier' : 'err_party_credit');
    }
    if (hasFlags && !acknowledged) out.add('err_ack');
    return out;
  }

  PostRequest toRequest(AppSettings s, {String? warehouseId}) {
    final t = type!;
    final totals = this.totals(s);
    final paid = effectivePaid(totals.total);
    final kind = t.partyKind;
    return PostRequest(
      uuid: uuid,
      type: t,
      lines: [
        for (final l in lines)
          LineInput(
            productId: l.productId!,
            unitName: l.unit.name,
            unitFactorMilli: l.unit.factorMilli,
            qtyMilli: l.qtyMilli,
            ratePaise: t.needsRate ? (l.ratePaise ?? 0) : 0,
            gstBps: l.gstBps,
            batchNo: l.batchNo,
            expiry: l.expiry,
            batchId: (t == TxnType.purchaseReturn || t == TxnType.saleReturn) ? l.batchId : null,
          )
      ],
      customerId: kind == PartyKind.customer ? partyId : null,
      supplierId: kind == PartyKind.supplier ? partyId : null,
      discountPaise: t.isMoney ? discountPaise : 0,
      payments: t.isMoney && paid > 0 ? [PaymentInput(payMode, paid)] : const [],
      note: (note == null || note!.trim().isEmpty) ? null : note!.trim(),
      source: transcript != null ? 'VOICE' : 'MANUAL',
      transcript: transcript,
      warehouseId: warehouseId,
    );
  }
}
