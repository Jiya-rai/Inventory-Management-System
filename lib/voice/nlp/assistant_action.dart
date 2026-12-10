import '../../domain/enums.dart';

/// Non-transaction actions understood by the offline assistant. Mutating actions
/// are always routed to an editable form/confirmation screen.
enum AssistantActionType {
  navigate,
  openProduct,
  editProduct,
  openParty,
  editParty,
  productStock,
  supplierBalance,
  customerBalance,
  supplierLots,
  supplierPurchaseHistory,
  productSources,
  expiryAlerts,
  lowStock,
  salesSummary,
  purchaseSummary,
  profitSummary,
  payment,
  createProduct,
  createParty,
  createExpense,
  startStockTransfer,
  expenseSummary,
  createWarehouse,
  warehouseStock,
  activateWarehouse,
}

class AssistantAction {
  const AssistantAction({
    required this.type,
    required this.transcript,
    this.route,
    this.productId,
    this.productName,
    this.partyId,
    this.partyName,
    this.partyKind,
    this.amountPaise,
    this.payMode,
    this.formName,
    this.expenseCategory,
    this.warehouseFromId,
    this.warehouseFromName,
    this.warehouseToId,
    this.warehouseToName,
    this.warehouseId,
    this.quantityBaseMilli,
  });

  final AssistantActionType type;
  final String transcript;
  final String? route;
  final String? productId;
  final String? productName;
  final String? partyId;
  final String? partyName;
  final PartyKind? partyKind;
  final int? amountPaise;
  final PayMode? payMode;
  /// Initial name for a normal editable product/customer/supplier form.
  final String? formName;
  final String? expenseCategory;
  final String? warehouseFromId;
  final String? warehouseFromName;
  final String? warehouseToId;
  final String? warehouseToName;
  final String? warehouseId;
  final int? quantityBaseMilli;
}
