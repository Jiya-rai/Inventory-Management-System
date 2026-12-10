import 'enums.dart';

class UnitOption {
  const UnitOption({
    required this.name,
    required this.factorMilli,
    this.salePricePaise = 0,
    this.costPricePaise = 0,
    this.isDefault = false,
    this.barcode,
  });

  final String name;
  final int factorMilli;
  final int salePricePaise;
  final int costPricePaise;
  final bool isDefault;
  final String? barcode;

  UnitOption copyWith({
    String? name,
    int? factorMilli,
    int? salePricePaise,
    int? costPricePaise,
    bool? isDefault,
    String? barcode,
  }) =>
      UnitOption(
        name: name ?? this.name,
        factorMilli: factorMilli ?? this.factorMilli,
        salePricePaise: salePricePaise ?? this.salePricePaise,
        costPricePaise: costPricePaise ?? this.costPricePaise,
        isDefault: isDefault ?? this.isDefault,
        barcode: barcode ?? this.barcode,
      );
}

enum StockFilter { all, low, out }

class ProductRow {
  const ProductRow({
    required this.id,
    required this.name,
    required this.aliases,
    required this.barcode,
    required this.baseUnit,
    required this.gstBps,
    required this.lowStockMilli,
    required this.stockMilli,
    required this.isActive,
    this.defaultUnit,
  });

  final String id;
  final String name;
  final String aliases;
  final String? barcode;
  final String baseUnit;
  final int gstBps;
  final int lowStockMilli;
  final int stockMilli;
  final bool isActive;
  final UnitOption? defaultUnit;

  bool get isLow => lowStockMilli > 0 && stockMilli <= lowStockMilli;
}

class ProductInput {
  ProductInput({
    this.id,
    required this.name,
    this.aliases = '',
    this.barcode,
    this.categoryId,
    this.baseUnit = 'kg',
    this.gstBps = 0,
    this.lowStockMilli = 0,
    required this.units,
  });

  final String? id;
  final String name;
  final String aliases;
  final String? barcode;
  final String? categoryId;
  final String baseUnit;
  final int gstBps;
  final int lowStockMilli;
  final List<UnitOption> units;
}

class BatchRow {
  const BatchRow({
    required this.id,
    required this.productId,
    required this.productName,
    required this.batchNo,
    required this.expiry,
    required this.receivedAt,
    required this.qtyReceivedMilli,
    required this.costTotalPaise,
    required this.balanceMilli,
    required this.baseUnit,
    this.supplierId,
    this.supplierName,
    this.purchaseInvoice,
    this.unitCostPaise = 0,
  });

  final String id;
  final String productId;
  final String productName;
  final String batchNo;
  final DateTime? expiry;
  final DateTime receivedAt;
  final int qtyReceivedMilli;
  final int costTotalPaise;
  final int balanceMilli;
  final String baseUnit;
  final String? supplierId;
  final String? supplierName;
  final String? purchaseInvoice;
  /// Effective cost in paise per base unit.
  final int unitCostPaise;

  bool isExpiredAt(DateTime startOfToday) =>
      expiry != null && expiry!.isBefore(startOfToday);
}


/// A batch originally sold to one customer, with the quantity still eligible
/// for return. This is different from current on-hand stock: the customer may
/// return goods even when the same original lot has since been sold again.
class ReturnableSaleBatchRow {
  const ReturnableSaleBatchRow({
    required this.id,
    required this.productId,
    required this.productName,
    required this.baseUnit,
    required this.batchNo,
    required this.expiry,
    required this.receivedAt,
    required this.saleAt,
    required this.soldMilli,
    required this.returnedMilli,
    required this.returnableMilli,
    required this.unitCostPaise,
    this.supplierName,
    this.purchaseInvoice,
  });

  final String id;
  final String productId;
  final String productName;
  final String baseUnit;
  final String batchNo;
  final DateTime? expiry;
  final DateTime receivedAt;
  final DateTime saleAt;
  final int soldMilli;
  final int returnedMilli;
  final int returnableMilli;
  final int unitCostPaise;
  final String? supplierName;
  final String? purchaseInvoice;
}

class SupplierPurchaseProductRow {
  const SupplierPurchaseProductRow({
    required this.productId,
    required this.productName,
    required this.baseUnit,
    required this.purchasedMilli,
    required this.returnedMilli,
    required this.purchasedValuePaise,
    required this.returnedValuePaise,
  });

  final String productId;
  final String productName;
  final String baseUnit;
  final int purchasedMilli;
  final int returnedMilli;
  final int purchasedValuePaise;
  final int returnedValuePaise;
  int get netPurchasedMilli => purchasedMilli - returnedMilli;
  int get netValuePaise => purchasedValuePaise - returnedValuePaise;
}

class SupplierPurchaseSummary {
  const SupplierPurchaseSummary({
    required this.invoiceCount,
    required this.purchaseValuePaise,
    required this.returnValuePaise,
    required this.products,
  });

  final int invoiceCount;
  final int purchaseValuePaise;
  final int returnValuePaise;
  final List<SupplierPurchaseProductRow> products;
  int get netValuePaise => purchaseValuePaise - returnValuePaise;
}

/// Supplier's purchase roll-up plus every original purchase lot, including lots
/// that have since been fully sold or returned.
class SupplierPurchaseHistory {
  const SupplierPurchaseHistory({required this.summary, required this.lots});

  final SupplierPurchaseSummary summary;
  final List<BatchRow> lots;
}

class LedgerRow {
  const LedgerRow({
    required this.id,
    required this.productId,
    required this.productName,
    required this.baseUnit,
    required this.batchNo,
    required this.movementType,
    required this.qtyBaseMilli,
    required this.valuePaise,
    required this.createdAt,
    required this.invoiceNo,
    required this.note,
  });

  final String id;
  final String productId;
  final String productName;
  final String baseUnit;
  final String? batchNo;
  final String movementType;
  final int qtyBaseMilli;
  final int valuePaise;
  final DateTime createdAt;
  final String? invoiceNo;
  final String? note;
}

class PartyRow {
  const PartyRow({
    required this.id,
    required this.kind,
    required this.name,
    this.phone,
    this.address,
    this.gstin,
    this.aliases = '',
    this.balancePaise = 0,
  });

  final String id;
  final PartyKind kind;
  final String name;
  final String? phone;
  final String? address;
  final String? gstin;
  final String aliases;

  /// Customers: amount they owe us (+). Suppliers: amount we owe them (+).
  final int balancePaise;
}

class PartyInput {
  PartyInput({
    this.id,
    required this.kind,
    required this.name,
    this.phone,
    this.address,
    this.gstin,
    this.aliases = '',
  });

  final String? id;
  final PartyKind kind;
  final String name;
  final String? phone;
  final String? address;
  final String? gstin;
  final String aliases;
}

class PartyEntry {
  const PartyEntry({
    required this.at,
    required this.label,
    required this.ref,
    required this.deltaPaise,
    required this.balanceAfter,
    required this.isPayment,
  });

  final DateTime at;
  final String label;
  final String ref;
  final int deltaPaise;
  final int balanceAfter;
  final bool isPayment;
}

class TxnListRow {
  const TxnListRow({
    required this.id,
    required this.invoiceNo,
    required this.type,
    required this.partyName,
    required this.totalPaise,
    required this.paidPaise,
    required this.createdAt,
  });

  final String id;
  final String invoiceNo;
  final TxnType type;
  final String? partyName;
  final int totalPaise;
  final int paidPaise;
  final DateTime createdAt;
}

class PaymentRow {
  const PaymentRow({
    required this.id,
    required this.partyName,
    required this.kind,
    required this.direction,
    required this.mode,
    required this.amountPaise,
    required this.createdAt,
    required this.invoiceNo,
    required this.note,
  });

  final String id;
  final String? partyName;
  final PartyKind? kind;
  final String direction;
  final String mode;
  final int amountPaise;
  final DateTime createdAt;
  final String? invoiceNo;
  final String? note;
}

class DateRange {
  const DateRange(this.from, this.to);

  /// [from, to)
  final DateTime from;
  final DateTime to;

  factory DateRange.today() {
    final n = DateTime.now();
    final s = DateTime(n.year, n.month, n.day);
    return DateRange(s, s.add(const Duration(days: 1)));
  }

  factory DateRange.lastDays(int days) {
    final n = DateTime.now();
    final s = DateTime(n.year, n.month, n.day);
    return DateRange(s.subtract(Duration(days: days - 1)), s.add(const Duration(days: 1)));
  }

  @override
  bool operator ==(Object other) =>
      other is DateRange && other.from == from && other.to == to;

  @override
  int get hashCode => Object.hash(from, to);
}

class DailyPoint {
  const DailyPoint(this.day, this.amountPaise);
  final String day;
  final int amountPaise;
}

class TopItem {
  const TopItem(this.name, this.baseUnit, this.qtyBaseMilli, this.amountPaise);
  final String name;
  final String baseUnit;
  final int qtyBaseMilli;
  final int amountPaise;
}

class TradeSummary {
  const TradeSummary({
    required this.gross,
    required this.returns,
    required this.discount,
    required this.tax,
    required this.bills,
    required this.byMode,
    required this.daily,
    required this.top,
    required this.rows,
  });

  final int gross;
  final int returns;
  final int discount;
  final int tax;
  final int bills;
  final Map<String, int> byMode;
  final List<DailyPoint> daily;
  final List<TopItem> top;
  final List<TxnListRow> rows;

  int get net => gross - returns;
}

class ProfitItem {
  const ProfitItem(this.name, this.revenuePaise, this.costPaise);
  final String name;
  final int revenuePaise;
  final int costPaise;
  int get profitPaise => revenuePaise - costPaise;
}

class ProfitSummary {
  const ProfitSummary(this.revenuePaise, this.costPaise, this.items, {this.expensesPaise = 0});
  final int revenuePaise;
  final int costPaise;
  final List<ProfitItem> items;
  final int expensesPaise;
  int get profitPaise => revenuePaise - costPaise;
  int get netProfitPaise => profitPaise - expensesPaise;
  double get marginPct => revenuePaise == 0 ? 0 : profitPaise * 100 / revenuePaise;
}

class DashboardData {
  const DashboardData({
    required this.salesTodayPaise,
    required this.billsToday,
    required this.cashToday,
    required this.digitalToday,
    required this.receivablePaise,
    required this.payablePaise,
    required this.lowStockCount,
    required this.expiringCount,
    required this.expiredCount,
    required this.recent,
    required this.dailySales,
    required this.topSelling,
  });

  final int salesTodayPaise;
  final int billsToday;
  final int cashToday;
  final int digitalToday;
  final int receivablePaise;
  final int payablePaise;
  final int lowStockCount;
  final int expiringCount;
  final int expiredCount;
  final List<TxnListRow> recent;
  final List<DailyPoint> dailySales;
  final List<TopItem> topSelling;
}
