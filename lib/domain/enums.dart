enum PartyKind { customer, supplier }

enum PayMode {
  cash('CASH'),
  upi('UPI'),
  card('CARD'),
  bank('BANK');

  const PayMode(this.code);
  final String code;
  String get labelKey => 'pay_$name';
  static PayMode fromCode(String c) =>
      PayMode.values.firstWhere((m) => m.code == c, orElse: () => PayMode.cash);
}

enum TxnType {
  sale('SALE', 'INV', -1),
  purchase('PURCHASE', 'PUR', 1),
  saleReturn('SALE_RETURN', 'SRN', 1),
  purchaseReturn('PURCHASE_RETURN', 'PRN', -1),
  adjustIn('ADJUST_IN', 'ADI', 1),
  adjustOut('ADJUST_OUT', 'ADO', -1),
  damage('DAMAGE', 'DMG', -1),
  expired('EXPIRED', 'EXP', -1),
  opening('OPENING', 'OPN', 1);

  const TxnType(this.code, this.prefix, this.stockSign);
  final String code;
  final String prefix;

  /// +1 stock comes in, -1 stock goes out.
  final int stockSign;

  String get labelKey => 'txn_$name';

  static TxnType fromCode(String c) =>
      TxnType.values.firstWhere((t) => t.code == c);

  /// Types that involve money (bill, payments, party balance).
  bool get isMoney =>
      this == sale ||
      this == purchase ||
      this == saleReturn ||
      this == purchaseReturn;

  /// Types that take a rate per unit on each line.
  bool get needsRate => isMoney || this == opening;

  PartyKind? get partyKind {
    switch (this) {
      case sale:
      case saleReturn:
        return PartyKind.customer;
      case purchase:
      case purchaseReturn:
        return PartyKind.supplier;
      default:
        return null;
    }
  }

  /// True when the shop RECEIVES money for this type (sale, purchase return).
  bool get paymentIn => this == sale || this == purchaseReturn;

  bool get isIncoming => stockSign > 0;
}

/// Fields of a voice draft that can be missing or uncertain.
enum DraftField { type, product, quantity, unit, rate, party, paymentMode }
