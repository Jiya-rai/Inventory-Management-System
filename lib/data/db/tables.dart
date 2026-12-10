import 'package:drift/drift.dart';

// Money = integer paise. Quantity = integer milli-units. IDs = UUID v4 strings.
// Stock is NEVER stored as an editable number: it is always SUM(stock_ledger.qty_base_milli).

@DataClassName('Category')
class Categories extends Table {
  TextColumn get id => text()();
  TextColumn get name => text().unique()();
  DateTimeColumn get createdAt => dateTime()();

  @override
  Set<Column> get primaryKey => {id};
}

@DataClassName('Product')
class Products extends Table {
  TextColumn get id => text()();
  TextColumn get name => text()();
  // Comma separated voice aliases, e.g. "urea, यूरिया, yuriya"
  TextColumn get aliases => text().withDefault(const Constant(''))();
  TextColumn get barcode => text().nullable()();
  TextColumn get categoryId =>
      text().nullable().references(Categories, #id)();
  // Smallest unit the stock ledger counts in (kg, pcs, ltr...).
  TextColumn get baseUnit => text().withDefault(const Constant('kg'))();
  // GST rate in basis points: 500 = 5%.
  IntColumn get gstBps => integer().withDefault(const Constant(0))();
  // Low-stock threshold in base-unit milli. 0 = no alert.
  IntColumn get lowStockMilli => integer().withDefault(const Constant(0))();
  BoolColumn get isActive => boolean().withDefault(const Constant(true))();
  TextColumn get searchText => text().withDefault(const Constant(''))();
  DateTimeColumn get createdAt => dateTime()();
  DateTimeColumn get updatedAt => dateTime()();

  @override
  Set<Column> get primaryKey => {id};
}

@DataClassName('ProductUnit')
class ProductUnits extends Table {
  TextColumn get id => text()();
  TextColumn get productId => text().references(Products, #id)();
  TextColumn get name => text()();
  // How many BASE units in one of this unit, in milli. Base unit itself = 1000.
  IntColumn get factorMilli => integer()();
  IntColumn get salePricePaise => integer().withDefault(const Constant(0))();
  IntColumn get costPricePaise => integer().withDefault(const Constant(0))();
  TextColumn get barcode => text().nullable()();
  BoolColumn get isDefault => boolean().withDefault(const Constant(false))();
  IntColumn get sortOrder => integer().withDefault(const Constant(0))();

  @override
  Set<Column> get primaryKey => {id};

  @override
  List<Set<Column>> get uniqueKeys => [
        {productId, name}
      ];
}

@DataClassName('Customer')
class Customers extends Table {
  TextColumn get id => text()();
  TextColumn get name => text()();
  TextColumn get phone => text().nullable()();
  TextColumn get address => text().nullable()();
  TextColumn get gstin => text().nullable()();
  TextColumn get aliases => text().withDefault(const Constant(''))();
  BoolColumn get isActive => boolean().withDefault(const Constant(true))();
  DateTimeColumn get createdAt => dateTime()();

  @override
  Set<Column> get primaryKey => {id};
}

@DataClassName('Supplier')
class Suppliers extends Table {
  TextColumn get id => text()();
  TextColumn get name => text()();
  TextColumn get phone => text().nullable()();
  TextColumn get address => text().nullable()();
  TextColumn get gstin => text().nullable()();
  TextColumn get aliases => text().withDefault(const Constant(''))();
  BoolColumn get isActive => boolean().withDefault(const Constant(true))();
  DateTimeColumn get createdAt => dateTime()();

  @override
  Set<Column> get primaryKey => {id};
}

@DataClassName('StockBatch')
class Batches extends Table {
  TextColumn get id => text()();
  TextColumn get productId => text().references(Products, #id)();
  TextColumn get batchNo => text()();
  // Local midnight of the last valid day. Null = no expiry.
  DateTimeColumn get expiryDate => dateTime().nullable()();
  DateTimeColumn get receivedAt => dateTime()();
  IntColumn get qtyReceivedMilli => integer()();
  IntColumn get costTotalPaise => integer()();
  // Transaction type that created this batch (PURCHASE, OPENING, ...).
  TextColumn get source => text().withDefault(const Constant(''))();

  @override
  Set<Column> get primaryKey => {id};
}

@DataClassName('Txn')
class Txns extends Table {
  @override
  String get tableName => 'transactions';

  TextColumn get id => text()();
  TextColumn get invoiceNo => text().unique()();
  TextColumn get type => text()();
  TextColumn get customerId => text().nullable().references(Customers, #id)();
  TextColumn get supplierId => text().nullable().references(Suppliers, #id)();
  IntColumn get subtotalPaise => integer()();
  IntColumn get discountPaise => integer().withDefault(const Constant(0))();
  IntColumn get taxPaise => integer().withDefault(const Constant(0))();
  IntColumn get totalPaise => integer()();
  BoolColumn get pricesIncludeGst =>
      boolean().withDefault(const Constant(false))();
  TextColumn get note => text().nullable()();
  // MANUAL or VOICE
  TextColumn get source => text().withDefault(const Constant('MANUAL'))();
  TextColumn get voiceTranscript => text().nullable()();
  DateTimeColumn get createdAt => dateTime()();

  @override
  Set<Column> get primaryKey => {id};
}

@DataClassName('TxnItem')
class TxnItems extends Table {
  @override
  String get tableName => 'transaction_items';

  TextColumn get id => text()();
  TextColumn get txnId => text().references(Txns, #id)();
  TextColumn get productId => text().references(Products, #id)();
  // Snapshots so old bills never change when a product is renamed.
  TextColumn get productName => text()();
  TextColumn get unitName => text()();
  IntColumn get unitFactorMilli => integer()();
  IntColumn get qtyMilli => integer()();
  IntColumn get ratePaise => integer()();
  IntColumn get grossPaise => integer()();
  IntColumn get discountPaise => integer().withDefault(const Constant(0))();
  IntColumn get taxPaise => integer().withDefault(const Constant(0))();
  IntColumn get gstBps => integer().withDefault(const Constant(0))();
  TextColumn get batchNo => text().nullable()();

  @override
  Set<Column> get primaryKey => {id};
}

@DataClassName('LedgerEntry')
class StockLedger extends Table {
  @override
  String get tableName => 'stock_ledger';

  TextColumn get id => text()();
  TextColumn get productId => text().references(Products, #id)();
  TextColumn get batchId => text().nullable().references(Batches, #id)();
  TextColumn get txnId => text().nullable().references(Txns, #id)();
  TextColumn get txnItemId => text().nullable()();
  TextColumn get movementType => text()();
  // Signed, base-unit milli. + stock in, - stock out.
  IntColumn get qtyBaseMilli => integer()();
  // Signed cost value of this movement in paise (same sign as qty).
  IntColumn get valuePaise => integer().withDefault(const Constant(0))();
  TextColumn get note => text().nullable()();
  DateTimeColumn get createdAt => dateTime()();

  @override
  Set<Column> get primaryKey => {id};
}

@DataClassName('Payment')
class Payments extends Table {
  TextColumn get id => text()();
  TextColumn get txnId => text().nullable().references(Txns, #id)();
  TextColumn get customerId => text().nullable().references(Customers, #id)();
  TextColumn get supplierId => text().nullable().references(Suppliers, #id)();
  // IN = money received by the shop, OUT = money paid by the shop.
  TextColumn get direction => text()();
  TextColumn get mode => text()();
  IntColumn get amountPaise => integer()();
  TextColumn get note => text().nullable()();
  DateTimeColumn get createdAt => dateTime()();

  @override
  Set<Column> get primaryKey => {id};
}

@DataClassName('SettingRow')
class SettingRows extends Table {
  @override
  String get tableName => 'settings';

  TextColumn get settingKey => text()();
  TextColumn get settingValue => text()();

  @override
  Set<Column> get primaryKey => {settingKey};
}

@DataClassName('AuditLog')
class AuditLogs extends Table {
  TextColumn get id => text()();
  TextColumn get entity => text()();
  TextColumn get entityId => text()();
  TextColumn get action => text()();
  TextColumn get detail => text().withDefault(const Constant(''))();
  DateTimeColumn get createdAt => dateTime()();

  @override
  Set<Column> get primaryKey => {id};
}
