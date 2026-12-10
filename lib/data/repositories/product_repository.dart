import 'dart:convert';

import 'package:drift/drift.dart';

import '../../core/utils/dates.dart';
import '../../core/utils/ids.dart';
import '../../domain/models.dart';
import '../db/app_database.dart';

class ValidationError implements Exception {
  ValidationError(this.code, this.message);
  final String code;
  final String message;
  @override
  String toString() => message;
}

class ProductRepository {
  ProductRepository(this.db);
  final AppDatabase db;

  // Base select: one row per active product with computed stock (from the ledger)
  // and its default unit.
  static const String _baseSql = '''
SELECT p.id AS id, p.name AS name, p.aliases AS aliases, p.barcode AS barcode,
  p.base_unit AS base_unit, p.gst_bps AS gst_bps, p.low_stock_milli AS low_stock_milli,
  p.is_active AS is_active,
  COALESCE((SELECT SUM(l.qty_base_milli) FROM warehouse_stock_ledger l WHERE l.product_id = p.id AND l.warehouse_id = COALESCE((SELECT setting_value FROM settings WHERE setting_key = 'active_warehouse_id'), 'default-main-godown')), 0) AS stock,
  du.name AS du_name, du.factor_milli AS du_factor,
  du.sale_price_paise AS du_sale, du.cost_price_paise AS du_cost
FROM products p
LEFT JOIN product_units du ON du.product_id = p.id AND du.is_default = 1
WHERE p.is_active = 1''';

  ProductRow _map(QueryRow r) {
    final duName = r.readNullable<String>('du_name');
    return ProductRow(
      id: r.read<String>('id'),
      name: r.read<String>('name'),
      aliases: r.read<String>('aliases'),
      barcode: r.readNullable<String>('barcode'),
      baseUnit: r.read<String>('base_unit'),
      gstBps: r.read<int>('gst_bps'),
      lowStockMilli: r.read<int>('low_stock_milli'),
      stockMilli: r.read<int>('stock'),
      isActive: r.read<int>('is_active') == 1,
      defaultUnit: duName == null
          ? null
          : UnitOption(
              name: duName,
              factorMilli: r.read<int>('du_factor'),
              salePricePaise: r.read<int>('du_sale'),
              costPricePaise: r.read<int>('du_cost'),
              isDefault: true,
            ),
    );
  }

  Selectable<QueryRow> _listQuery(String query, StockFilter filter, int limit) {
    final terms = query
        .toLowerCase()
        .replaceAll('%', ' ')
        .replaceAll('_', ' ')
        .split(RegExp(r'\s+'))
        .where((t) => t.isNotEmpty)
        .toList();
    final vars = <Variable>[];
    final where = StringBuffer();
    for (final t in terms) {
      where.write(' AND p.search_text LIKE ?');
      vars.add(Variable.withString('%$t%'));
    }
    String outer = '';
    if (filter == StockFilter.low) {
      outer = ' AND low_stock_milli > 0 AND stock <= low_stock_milli';
    } else if (filter == StockFilter.out) {
      outer = ' AND stock <= 0';
    }
    final sql = 'SELECT * FROM ($_baseSql$where) WHERE 1=1$outer '
        'ORDER BY name COLLATE NOCASE LIMIT $limit';
    return db.customSelect(sql,
        variables: vars,
        readsFrom: {db.products, db.stockLedger, db.productUnits, db.settingRows, db.auditLogs});
  }

  Stream<List<ProductRow>> watchList(
          {String query = '', StockFilter filter = StockFilter.all, int limit = 300}) =>
      _listQuery(query, filter, limit).watch().map((rs) => rs.map(_map).toList());

  Future<List<ProductRow>> search(String query, {int limit = 30}) async =>
      (await _listQuery(query, StockFilter.all, limit).get()).map(_map).toList();

  Stream<ProductRow?> watchOne(String id) => db
          .customSelect('$_baseSql AND p.id = ?',
              variables: [Variable.withString(id)],
              readsFrom: {db.products, db.stockLedger, db.productUnits, db.settingRows, db.auditLogs})
          .watch()
          .map((rs) => rs.isEmpty ? null : _map(rs.first));

  Future<ProductRow?> getRow(String id) async {
    final rs = await db.customSelect('$_baseSql AND p.id = ?',
        variables: [Variable.withString(id)],
        readsFrom: {db.products, db.stockLedger, db.productUnits, db.settingRows, db.auditLogs}).get();
    return rs.isEmpty ? null : _map(rs.first);
  }

  Future<ProductRow?> findByBarcode(String code) async {
    final rs = await db.customSelect(
        '$_baseSql AND (p.barcode = ? OR EXISTS '
        '(SELECT 1 FROM product_units u WHERE u.product_id = p.id AND u.barcode = ?)) LIMIT 1',
        variables: [Variable.withString(code), Variable.withString(code)],
        readsFrom: {db.products, db.stockLedger, db.productUnits, db.settingRows, db.auditLogs}).get();
    return rs.isEmpty ? null : _map(rs.first);
  }

  static UnitOption _unit(ProductUnit u) => UnitOption(
        name: u.name,
        factorMilli: u.factorMilli,
        salePricePaise: u.salePricePaise,
        costPricePaise: u.costPricePaise,
        isDefault: u.isDefault,
        barcode: u.barcode,
      );

  Future<List<UnitOption>> unitsOf(String productId) async {
    final rows = await (db.select(db.productUnits)
          ..where((u) => u.productId.equals(productId))
          ..orderBy([(u) => OrderingTerm.asc(u.sortOrder)]))
        .get();
    return rows.map(_unit).toList();
  }

  Stream<List<UnitOption>> watchUnits(String productId) => (db
          .select(db.productUnits)
        ..where((u) => u.productId.equals(productId))
        ..orderBy([(u) => OrderingTerm.asc(u.sortOrder)]))
      .watch()
      .map((rows) => rows.map(_unit).toList());

  Future<Product?> getProduct(String id) =>
      (db.select(db.products)..where((p) => p.id.equals(id))).getSingleOrNull();

  Future<String?> categoryIdOf(String productId) async =>
      (await getProduct(productId))?.categoryId;

  // ---------------------------------------------------------------- categories
  Stream<List<Category>> watchCategories() => (db.select(db.categories)
        ..orderBy([(c) => OrderingTerm.asc(c.name)]))
      .watch();

  Future<String> addCategory(String name) async {
    final n = name.trim();
    final existing = await (db.select(db.categories)
          ..where((c) => c.name.equals(n)))
        .getSingleOrNull();
    if (existing != null) return existing.id;
    final id = newId();
    await db.into(db.categories).insert(
        CategoriesCompanion.insert(id: id, name: n, createdAt: DateTime.now()));
    return id;
  }

  // ---------------------------------------------------------------- save
  static String buildSearchText(ProductInput i) {
    final parts = <String>[
      i.name,
      i.aliases,
      i.barcode ?? '',
      ...i.units.map((u) => u.barcode ?? ''),
    ];
    return parts.join(' ').toLowerCase();
  }

  /// Creates or updates a product and replaces its unit list. Stock is NOT touched here:
  /// opening stock must go through the transaction engine (TxnType.opening).
  Future<String> save(ProductInput i) async {
    final name = i.name.trim();
    if (name.isEmpty) throw ValidationError('NAME_REQUIRED', 'Product name is required');
    if (i.units.isEmpty) {
      throw ValidationError('UNIT_REQUIRED', 'Add at least one unit');
    }
    final barcode = (i.barcode ?? '').trim();
    if (barcode.isNotEmpty) {
      final clash = await (db.select(db.products)
            ..where((p) => p.barcode.equals(barcode) & p.id.equals(i.id ?? '').not()))
          .get();
      if (clash.isNotEmpty) {
        throw ValidationError('BARCODE_EXISTS', 'This barcode is already used by ${clash.first.name}');
      }
    }
    // Make sure there is a base unit row (factor 1) and exactly one default unit.
    var units = [...i.units];
    if (!units.any((u) => u.factorMilli == 1000)) {
      units.insert(0, UnitOption(name: i.baseUnit, factorMilli: 1000));
    }
    var defaultIdx = units.indexWhere((u) => u.isDefault);
    if (defaultIdx < 0) defaultIdx = 0;
    units = [
      for (var k = 0; k < units.length; k++)
        units[k].copyWith(isDefault: k == defaultIdx)
    ];
    final names = <String>{};
    for (final u in units) {
      if (u.name.trim().isEmpty || u.factorMilli <= 0) {
        throw ValidationError('UNIT_INVALID', 'Each unit needs a name and a size');
      }
      if (!names.add(u.name.trim().toLowerCase())) {
        throw ValidationError('UNIT_DUPLICATE', 'Duplicate unit name: ${u.name}');
      }
    }

    return db.transaction(() async {
      final now = DateTime.now();
      final id = i.id ?? newId();
      final search = buildSearchText(ProductInput(
          name: name,
          aliases: i.aliases,
          barcode: barcode,
          units: units,
          baseUnit: i.baseUnit));
      if (i.id == null) {
        await db.into(db.products).insert(ProductsCompanion.insert(
              id: id,
              name: name,
              createdAt: now,
              updatedAt: now,
              aliases: Value(i.aliases.trim()),
              barcode: Value(barcode.isEmpty ? null : barcode),
              categoryId: Value(i.categoryId),
              baseUnit: Value(i.baseUnit),
              gstBps: Value(i.gstBps),
              lowStockMilli: Value(i.lowStockMilli),
              searchText: Value(search),
            ));
      } else {
        await (db.update(db.products)..where((p) => p.id.equals(id))).write(
            ProductsCompanion(
          name: Value(name),
          aliases: Value(i.aliases.trim()),
          barcode: Value(barcode.isEmpty ? null : barcode),
          categoryId: Value(i.categoryId),
          baseUnit: Value(i.baseUnit),
          gstBps: Value(i.gstBps),
          lowStockMilli: Value(i.lowStockMilli),
          searchText: Value(search),
          updatedAt: Value(now),
        ));
      }
      // units: keep ids for unchanged names, delete removed, insert new
      final existing = await (db.select(db.productUnits)
            ..where((u) => u.productId.equals(id)))
          .get();
      final byName = {for (final u in existing) u.name.toLowerCase(): u};
      final keep = <String>{};
      for (var idx = 0; idx < units.length; idx++) {
        final u = units[idx];
        final found = byName[u.name.trim().toLowerCase()];
        final ub = (u.barcode ?? '').trim();
        if (found != null) {
          keep.add(found.id);
          await (db.update(db.productUnits)..where((x) => x.id.equals(found.id)))
              .write(ProductUnitsCompanion(
            name: Value(u.name.trim()),
            factorMilli: Value(u.factorMilli),
            salePricePaise: Value(u.salePricePaise),
            costPricePaise: Value(u.costPricePaise),
            barcode: Value(ub.isEmpty ? null : ub),
            isDefault: Value(u.isDefault),
            sortOrder: Value(idx),
          ));
        } else {
          final uid = newId();
          keep.add(uid);
          await db.into(db.productUnits).insert(ProductUnitsCompanion.insert(
                id: uid,
                productId: id,
                name: u.name.trim(),
                factorMilli: u.factorMilli,
                salePricePaise: Value(u.salePricePaise),
                costPricePaise: Value(u.costPricePaise),
                barcode: Value(ub.isEmpty ? null : ub),
                isDefault: Value(u.isDefault),
                sortOrder: Value(idx),
              ));
        }
      }
      for (final e in existing) {
        if (!keep.contains(e.id)) {
          await (db.delete(db.productUnits)..where((x) => x.id.equals(e.id))).go();
        }
      }
      await db.into(db.auditLogs).insert(AuditLogsCompanion.insert(
            id: newId(),
            entity: 'product',
            entityId: id,
            action: i.id == null ? 'CREATE' : 'UPDATE',
            createdAt: now,
            detail: Value(jsonEncode({'name': name})),
          ));
      return id;
    });
  }

  Future<void> updateAliases(String productId, String aliases) async {
    final p = await getProduct(productId);
    if (p == null) return;
    final units = await unitsOf(productId);
    final search = buildSearchText(ProductInput(
        name: p.name,
        aliases: aliases,
        barcode: p.barcode,
        units: units,
        baseUnit: p.baseUnit));
    await (db.update(db.products)..where((x) => x.id.equals(productId))).write(
        ProductsCompanion(
            aliases: Value(aliases.trim()),
            searchText: Value(search),
            updatedAt: Value(DateTime.now())));
  }

  /// Products with ledger history are never deleted, only hidden.
  Future<void> setActive(String id, bool active) async {
    await (db.update(db.products)..where((p) => p.id.equals(id))).write(
        ProductsCompanion(isActive: Value(active), updatedAt: Value(DateTime.now())));
    await db.into(db.auditLogs).insert(
        AuditLogsCompanion.insert(
          id: newId(),
          entity: 'product',
          entityId: id,
          action: active ? 'RESTORE' : 'HIDE',
          createdAt: DateTime.now(),
        ));
  }

  // ---------------------------------------------------------------- batches
  static const String _batchSql = '''
SELECT b.id AS id, b.product_id AS product_id, p.name AS product_name, p.base_unit AS base_unit,
  b.batch_no AS batch_no, b.expiry_date AS expiry_date, b.received_at AS received_at,
  b.qty_received_milli AS qty_received, b.cost_total_paise AS cost_total,
  CASE WHEN b.qty_received_milli > 0 THEN CAST((b.cost_total_paise * 1000) / b.qty_received_milli AS INTEGER) ELSE 0 END AS unit_cost,
  source_txn.supplier_id AS supplier_id, supplier.name AS supplier_name,
  source_txn.invoice_no AS purchase_invoice,
  COALESCE(SUM(l.qty_base_milli), 0) AS bal
FROM batches b
JOIN products p ON p.id = b.product_id
LEFT JOIN stock_ledger l ON l.batch_id = b.id
LEFT JOIN transactions source_txn ON source_txn.id = (
  SELECT origin.txn_id FROM stock_ledger origin
  JOIN transactions origin_txn ON origin_txn.id = origin.txn_id
  WHERE origin.batch_id = b.id AND origin.qty_base_milli > 0 AND origin_txn.type = 'PURCHASE'
  ORDER BY origin.created_at ASC, origin.rowid ASC LIMIT 1
)
LEFT JOIN suppliers supplier ON supplier.id = source_txn.supplier_id''';

  static const String _warehouseBatchSql = '''
SELECT b.id AS id, b.product_id AS product_id, p.name AS product_name, p.base_unit AS base_unit,
  b.batch_no AS batch_no, b.expiry_date AS expiry_date, b.received_at AS received_at,
  b.qty_received_milli AS qty_received, b.cost_total_paise AS cost_total,
  CASE WHEN b.qty_received_milli > 0 THEN CAST((b.cost_total_paise * 1000) / b.qty_received_milli AS INTEGER) ELSE 0 END AS unit_cost,
  source_txn.supplier_id AS supplier_id, supplier.name AS supplier_name,
  source_txn.invoice_no AS purchase_invoice,
  COALESCE(SUM(l.qty_base_milli), 0) AS bal
FROM batches b
JOIN products p ON p.id = b.product_id
LEFT JOIN warehouse_stock_ledger l ON l.batch_id = b.id AND l.warehouse_id = COALESCE(
  (SELECT setting_value FROM settings WHERE setting_key='active_warehouse_id'),'default-main-godown')
LEFT JOIN transactions source_txn ON source_txn.id = (
  SELECT origin.txn_id FROM stock_ledger origin
  JOIN transactions origin_txn ON origin_txn.id = origin.txn_id
  WHERE origin.batch_id = b.id AND origin.qty_base_milli > 0 AND origin_txn.type = 'PURCHASE'
  ORDER BY origin.created_at ASC, origin.rowid ASC LIMIT 1
)
LEFT JOIN suppliers supplier ON supplier.id = source_txn.supplier_id''';

  BatchRow _mapBatch(QueryRow r) => BatchRow(
        id: r.read<String>('id'),
        productId: r.read<String>('product_id'),
        productName: r.read<String>('product_name'),
        baseUnit: r.read<String>('base_unit'),
        batchNo: r.read<String>('batch_no'),
        expiry: r.readNullable<DateTime>('expiry_date'),
        receivedAt: r.read<DateTime>('received_at'),
        qtyReceivedMilli: r.read<int>('qty_received'),
        costTotalPaise: r.read<int>('cost_total'),
        balanceMilli: r.read<int>('bal'),
        supplierId: r.readNullable<String>('supplier_id'),
        supplierName: r.readNullable<String>('supplier_name'),
        purchaseInvoice: r.readNullable<String>('purchase_invoice'),
        unitCostPaise: r.read<int>('unit_cost'),
      );

  /// Product photos are stored as compressed JPEG blobs in SQLite so encrypted
  /// database backups include them. The UI asks for a photo only when needed.
  Future<Uint8List?> imageBytesOf(String productId) async {
    final row = await db.customSelect(
      'SELECT image_data FROM product_media WHERE product_id = ?',
      variables: [Variable.withString(productId)],
    ).getSingleOrNull();
    return row?.readNullable<Uint8List>('image_data');
  }

  Stream<Uint8List?> watchImageBytes(String productId) => db.customSelect(
        'SELECT image_data FROM product_media WHERE product_id = ?',
        variables: [Variable.withString(productId)],
        // saveImageBytes/removeImage touch the products row after changing media.
        readsFrom: {db.products},
      ).watch().map((rows) => rows.isEmpty ? null : rows.first.readNullable<Uint8List>('image_data'));

  Future<void> saveImageBytes(String productId, Uint8List bytes) async {
    if (bytes.isEmpty) throw ValidationError('IMAGE_EMPTY', 'Selected product photo is empty');
    final exists = await (db.select(db.products)..where((p) => p.id.equals(productId))).getSingleOrNull();
    if (exists == null) throw ValidationError('PRODUCT_NOT_FOUND', 'Product not found');
    await db.customStatement(
      'INSERT INTO product_media(product_id, image_data, mime_type, updated_at) VALUES(?, ?, ?, ?) '
      'ON CONFLICT(product_id) DO UPDATE SET image_data=excluded.image_data, mime_type=excluded.mime_type, updated_at=excluded.updated_at',
      [productId, bytes, 'image/jpeg', DateTime.now().millisecondsSinceEpoch ~/ 1000],
    );
    // Touch the product row so product detail streams refresh after a photo change.
    await (db.update(db.products)..where((p) => p.id.equals(productId)))
        .write(ProductsCompanion(updatedAt: Value(DateTime.now())));
  }

  Future<void> removeImage(String productId) async {
    await db.customStatement('DELETE FROM product_media WHERE product_id = ?',
        [productId]);
    await (db.update(db.products)..where((p) => p.id.equals(productId)))
        .write(ProductsCompanion(updatedAt: Value(DateTime.now())));
  }

  Stream<List<BatchRow>> watchBatches(String productId, {bool onlyInStock = false}) => db
      .customSelect(
          '$_warehouseBatchSql WHERE b.product_id = ? GROUP BY b.id '
          '${onlyInStock ? 'HAVING bal > 0 ' : ''}'
          'ORDER BY CASE WHEN b.expiry_date IS NULL THEN 1 ELSE 0 END, b.expiry_date ASC, b.received_at ASC',
          variables: [Variable.withString(productId)],
          readsFrom: {db.batches, db.stockLedger, db.products, db.txns, db.suppliers, db.settingRows, db.auditLogs})
      .watch()
      .map((rs) => rs.map(_mapBatch).toList());

  /// Batches with stock whose expiry is on or before [until]. Includes already expired ones.
  Stream<List<BatchRow>> watchExpiryAlerts({int withinDays = 30}) {
    final until = Fmt.startOfDay(DateTime.now()).add(Duration(days: withinDays + 1));
    return db
        .customSelect(
            '$_warehouseBatchSql WHERE b.expiry_date IS NOT NULL AND b.expiry_date < ? '
            'GROUP BY b.id HAVING bal > 0 ORDER BY b.expiry_date ASC',
            variables: [Variable.withDateTime(until)],
            readsFrom: {db.batches, db.stockLedger, db.products, db.txns, db.suppliers, db.settingRows, db.auditLogs})
        .watch()
        .map((rs) => rs.map(_mapBatch).toList());
  }


  Future<List<BatchRow>> getBatches(String productId, {bool onlyInStock = false}) async =>
      (await db.customSelect(
        '$_warehouseBatchSql WHERE b.product_id = ? GROUP BY b.id ${onlyInStock ? 'HAVING bal > 0 ' : ''}'
        'ORDER BY CASE WHEN b.expiry_date IS NULL THEN 1 ELSE 0 END, b.expiry_date ASC, b.received_at ASC',
        variables: [Variable.withString(productId)],
        readsFrom: {db.batches, db.stockLedger, db.products, db.txns, db.suppliers, db.settingRows, db.auditLogs},
      ).get()).map(_mapBatch).toList();

  /// Historical purchase quantities and values for a supplier. Sales consuming
  /// purchased lots are intentionally not counted as purchase returns.
  Future<SupplierPurchaseHistory> getSupplierPurchaseHistory(String supplierId) async {
    final totals = await db.customSelect(
      '''SELECT
        COALESCE(SUM(CASE WHEN type = 'PURCHASE' THEN 1 ELSE 0 END), 0) AS invoice_count,
        COALESCE(SUM(CASE WHEN type = 'PURCHASE' THEN total_paise ELSE 0 END), 0) AS purchase_value,
        COALESCE(SUM(CASE WHEN type = 'PURCHASE_RETURN' THEN total_paise ELSE 0 END), 0) AS return_value
        FROM transactions
        WHERE supplier_id = ? AND type IN ('PURCHASE', 'PURCHASE_RETURN')''',
      variables: [Variable.withString(supplierId)],
      readsFrom: {db.txns},
    ).getSingle();
    final rows = await db.customSelect(
      '''SELECT p.id AS product_id, p.name AS product_name, p.base_unit AS base_unit,
        COALESCE(SUM(CASE WHEN t.type = 'PURCHASE' THEN l.qty_base_milli ELSE 0 END), 0) AS purchased_qty,
        COALESCE(SUM(CASE WHEN t.type = 'PURCHASE_RETURN' THEN -l.qty_base_milli ELSE 0 END), 0) AS returned_qty,
        COALESCE(SUM(CASE WHEN t.type = 'PURCHASE' THEN l.value_paise ELSE 0 END), 0) AS purchased_value,
        COALESCE(SUM(CASE WHEN t.type = 'PURCHASE_RETURN' THEN -l.value_paise ELSE 0 END), 0) AS returned_value
        FROM stock_ledger l
        JOIN transactions t ON t.id = l.txn_id
        JOIN products p ON p.id = l.product_id
        WHERE t.supplier_id = ? AND t.type IN ('PURCHASE', 'PURCHASE_RETURN')
          AND l.movement_type IN ('PURCHASE', 'PURCHASE_RETURN')
        GROUP BY p.id, p.name, p.base_unit
        ORDER BY p.name COLLATE NOCASE''',
      variables: [Variable.withString(supplierId)],
      readsFrom: {db.stockLedger, db.txns, db.products},
    ).get();
    final summary = SupplierPurchaseSummary(
      invoiceCount: totals.read<int>('invoice_count'),
      purchaseValuePaise: totals.read<int>('purchase_value'),
      returnValuePaise: totals.read<int>('return_value'),
      products: [
        for (final row in rows)
          SupplierPurchaseProductRow(
            productId: row.read<String>('product_id'),
            productName: row.read<String>('product_name'),
            baseUnit: row.read<String>('base_unit'),
            purchasedMilli: row.read<int>('purchased_qty'),
            returnedMilli: row.read<int>('returned_qty'),
            purchasedValuePaise: row.read<int>('purchased_value'),
            returnedValuePaise: row.read<int>('returned_value'),
          ),
      ],
    );
    final lots = (await db.customSelect(
      '$_batchSql WHERE source_txn.supplier_id = ? GROUP BY b.id '
      'ORDER BY b.received_at DESC, b.rowid DESC',
      variables: [Variable.withString(supplierId)],
      readsFrom: {db.batches, db.stockLedger, db.products, db.txns, db.suppliers, db.settingRows, db.auditLogs},
    ).get()).map(_mapBatch).toList();
    return SupplierPurchaseHistory(summary: summary, lots: lots);
  }

  /// Current positive lots received from one supplier, including product and invoice provenance.
  Stream<List<BatchRow>> watchSupplierBatches(String supplierId) => db.customSelect(
      '$_batchSql WHERE source_txn.supplier_id = ? GROUP BY b.id HAVING bal > 0 '
      'ORDER BY p.name COLLATE NOCASE, CASE WHEN b.expiry_date IS NULL THEN 1 ELSE 0 END, b.expiry_date ASC, b.received_at ASC',
      variables: [Variable.withString(supplierId)],
      readsFrom: {db.batches, db.stockLedger, db.products, db.txns, db.suppliers, db.settingRows, db.auditLogs})
      .watch().map((rs) => rs.map(_mapBatch).toList());

  Future<List<BatchRow>> getSupplierBatches(String supplierId) async =>
      (await db.customSelect(
        '$_batchSql WHERE source_txn.supplier_id = ? GROUP BY b.id HAVING bal > 0 '
        'ORDER BY p.name COLLATE NOCASE, CASE WHEN b.expiry_date IS NULL THEN 1 ELSE 0 END, b.expiry_date ASC, b.received_at ASC',
        variables: [Variable.withString(supplierId)],
        readsFrom: {db.batches, db.stockLedger, db.products, db.txns, db.suppliers, db.settingRows, db.auditLogs},
      ).get()).map(_mapBatch).toList();

  /// Original lots sold to one customer that still have returnable quantity.
  /// Old versions created unlinked SALE_RETURN batches. Those legacy returns are
  /// allocated against the customer's oldest sold lots first so they cannot be
  /// returned a second time after upgrading.
  Future<List<ReturnableSaleBatchRow>> getSaleReturnBatches(
      String customerId, String productId) async {
    final rows = await db.customSelect("""
      WITH sold AS (
        SELECT l.batch_id AS batch_id,
          SUM(-l.qty_base_milli) AS sold_qty,
          MIN(t.created_at) AS sale_at
        FROM stock_ledger l
        JOIN transactions t ON t.id = l.txn_id
        WHERE l.product_id = ? AND l.movement_type = 'SALE'
          AND l.qty_base_milli < 0 AND l.batch_id IS NOT NULL
          AND t.customer_id = ?
        GROUP BY l.batch_id
      ), linked_returns AS (
        SELECT l.batch_id AS batch_id, SUM(l.qty_base_milli) AS returned_qty
        FROM stock_ledger l
        JOIN transactions t ON t.id = l.txn_id
        WHERE l.product_id = ? AND l.movement_type = 'SALE_RETURN'
          AND l.qty_base_milli > 0 AND t.customer_id = ?
          AND EXISTS (
            SELECT 1 FROM stock_ledger original_sale
            JOIN transactions original_txn ON original_txn.id = original_sale.txn_id
            WHERE original_sale.batch_id = l.batch_id
              AND original_sale.product_id = l.product_id
              AND original_sale.movement_type = 'SALE'
              AND original_sale.qty_base_milli < 0
              AND original_txn.customer_id = t.customer_id
              AND (original_sale.created_at < l.created_at
                OR (original_sale.created_at = l.created_at AND original_sale.rowid < l.rowid))
          )
        GROUP BY l.batch_id
      ), legacy_returns AS (
        SELECT COALESCE(SUM(l.qty_base_milli), 0) AS qty
        FROM stock_ledger l
        JOIN transactions t ON t.id = l.txn_id
        WHERE l.product_id = ? AND l.movement_type = 'SALE_RETURN'
          AND l.qty_base_milli > 0 AND t.customer_id = ?
          AND NOT EXISTS (
            SELECT 1 FROM stock_ledger old_sale
            JOIN transactions old_txn ON old_txn.id = old_sale.txn_id
            WHERE old_sale.batch_id = l.batch_id
              AND old_sale.product_id = l.product_id
              AND old_sale.movement_type = 'SALE'
              AND old_txn.customer_id = ?
              AND (old_sale.created_at < l.created_at
                OR (old_sale.created_at = l.created_at AND old_sale.rowid < l.rowid))
          )
      )
      SELECT b.id AS id, b.product_id AS product_id,
        p.name AS product_name, p.base_unit AS base_unit,
        b.batch_no AS batch_no, b.expiry_date AS expiry_date,
        b.received_at AS received_at, sold.sale_at AS sale_at,
        b.qty_received_milli AS qty_received,
        b.cost_total_paise AS cost_total,
        sold.sold_qty AS sold_qty,
        COALESCE(linked_returns.returned_qty, 0) AS linked_returned,
        legacy_returns.qty AS legacy_returned,
        source_txn.supplier_id AS supplier_id,
        supplier.name AS supplier_name,
        source_txn.invoice_no AS purchase_invoice
      FROM sold
      JOIN batches b ON b.id = sold.batch_id
      JOIN products p ON p.id = b.product_id
      LEFT JOIN linked_returns ON linked_returns.batch_id = b.id
      CROSS JOIN legacy_returns
      LEFT JOIN transactions source_txn ON source_txn.id = (
        SELECT origin.txn_id FROM stock_ledger origin
        JOIN transactions origin_txn ON origin_txn.id = origin.txn_id
        WHERE origin.batch_id = b.id AND origin.qty_base_milli > 0
          AND origin_txn.type = 'PURCHASE'
        ORDER BY origin.created_at ASC, origin.rowid ASC LIMIT 1
      )
      LEFT JOIN suppliers supplier ON supplier.id = source_txn.supplier_id
      ORDER BY sold.sale_at ASC, b.received_at ASC, b.rowid ASC
    """, variables: [
      Variable.withString(productId),
      Variable.withString(customerId),
      Variable.withString(productId),
      Variable.withString(customerId),
      Variable.withString(productId),
      Variable.withString(customerId),
      Variable.withString(customerId),
    ], readsFrom: {db.stockLedger, db.txns, db.batches, db.products, db.suppliers}).get();

    var legacyRemaining = rows.isEmpty ? 0 : rows.first.read<int>('legacy_returned');
    final result = <ReturnableSaleBatchRow>[];
    for (final row in rows) {
      final sold = row.read<int>('sold_qty');
      final linked = row.read<int>('linked_returned');
      final afterLinked = (sold - linked).clamp(0, sold).toInt();
      final legacyAllocated = afterLinked < legacyRemaining ? afterLinked : legacyRemaining;
      legacyRemaining -= legacyAllocated;
      final returnable = afterLinked - legacyAllocated;
      if (returnable <= 0) continue;
      final received = row.read<int>('qty_received');
      final cost = row.read<int>('cost_total');
      result.add(ReturnableSaleBatchRow(
        id: row.read<String>('id'),
        productId: row.read<String>('product_id'),
        productName: row.read<String>('product_name'),
        baseUnit: row.read<String>('base_unit'),
        batchNo: row.read<String>('batch_no'),
        expiry: row.readNullable<DateTime>('expiry_date'),
        receivedAt: row.read<DateTime>('received_at'),
        saleAt: row.read<DateTime>('sale_at'),
        soldMilli: sold,
        returnedMilli: sold - returnable,
        returnableMilli: returnable,
        unitCostPaise: received <= 0 ? 0 : (cost * 1000 + received ~/ 2) ~/ received,
        supplierName: row.readNullable<String>('supplier_name'),
        purchaseInvoice: row.readNullable<String>('purchase_invoice'),
      ));
    }
    return result;
  }

  Future<List<BatchRow>> getExpiryAlerts({int withinDays = 30}) async {
    final today = Fmt.startOfDay(DateTime.now());
    final until = today.add(Duration(days: withinDays + 1));
    return (await db.customSelect(
      '$_warehouseBatchSql WHERE b.expiry_date IS NOT NULL AND b.expiry_date < ? '
      'GROUP BY b.id HAVING bal > 0 '
      'ORDER BY b.expiry_date ASC, p.name COLLATE NOCASE',
      variables: [Variable.withDateTime(until)],
      readsFrom: {db.batches, db.stockLedger, db.products, db.txns, db.suppliers, db.settingRows, db.auditLogs},
    ).get()).map(_mapBatch).toList();
  }

  Future<List<ProductRow>> getLowStock({int limit = 300}) async =>
      (await _listQuery('', StockFilter.low, limit).get()).map(_map).toList();

  // ---------------------------------------------------------------- ledger
  Stream<List<LedgerRow>> watchLedger({String? productId, int limit = 300}) => db
      .customSelect(
          'SELECT l.id AS id, l.product_id AS product_id, p.name AS product_name, p.base_unit AS base_unit, '
          'b.batch_no AS batch_no, l.movement_type AS movement_type, l.qty_base_milli AS qty, '
          'l.value_paise AS value, l.created_at AS created_at, t.invoice_no AS invoice_no, l.note AS note '
          'FROM stock_ledger l JOIN products p ON p.id = l.product_id '
          'LEFT JOIN batches b ON b.id = l.batch_id '
          'LEFT JOIN transactions t ON t.id = l.txn_id '
          "WHERE (? = '' OR l.product_id = ?) "
          'ORDER BY l.created_at DESC, l.rowid DESC LIMIT $limit',
          variables: [
            Variable.withString(productId ?? ''),
            Variable.withString(productId ?? ''),
          ],
          readsFrom: {db.stockLedger, db.products, db.batches, db.txns})
      .watch()
      .map((rs) => rs
          .map((r) => LedgerRow(
                id: r.read<String>('id'),
                productId: r.read<String>('product_id'),
                productName: r.read<String>('product_name'),
                baseUnit: r.read<String>('base_unit'),
                batchNo: r.readNullable<String>('batch_no'),
                movementType: r.read<String>('movement_type'),
                qtyBaseMilli: r.read<int>('qty'),
                valuePaise: r.read<int>('value'),
                createdAt: r.read<DateTime>('created_at'),
                invoiceNo: r.readNullable<String>('invoice_no'),
                note: r.readNullable<String>('note'),
              ))
          .toList());
}
