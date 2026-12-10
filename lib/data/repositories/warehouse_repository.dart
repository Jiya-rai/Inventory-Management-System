import 'package:drift/drift.dart';

import '../../core/utils/ids.dart';
import '../db/app_database.dart';

class WarehouseInfo {
  const WarehouseInfo({
    required this.id,
    required this.name,
    required this.aliases,
    required this.isDefault,
    required this.isActive,
    this.address,
  });

  final String id;
  final String name;
  final String aliases;
  final bool isDefault;
  final bool isActive;
  final String? address;
}

class WarehouseBatchBalance {
  const WarehouseBatchBalance({
    required this.warehouseId,
    required this.warehouseName,
    required this.batchId,
    required this.productId,
    required this.productName,
    required this.baseUnit,
    required this.batchNo,
    required this.balanceMilli,
    required this.costPerBaseUnitPaise,
    required this.receivedAt,
    this.expiryDate,
    this.supplierName,
  });

  final String warehouseId;
  final String warehouseName;
  final String batchId;
  final String productId;
  final String productName;
  final String baseUnit;
  final String batchNo;
  final int balanceMilli;
  final int costPerBaseUnitPaise;
  final DateTime receivedAt;
  final DateTime? expiryDate;
  final String? supplierName;
}

class WarehouseProductBalance {
  const WarehouseProductBalance({
    required this.productId,
    required this.productName,
    required this.baseUnit,
    required this.balanceMilli,
  });

  final String productId;
  final String productName;
  final String baseUnit;
  final int balanceMilli;
}

class WarehouseRepository {
  WarehouseRepository(this.db);
  final AppDatabase db;

  Future<List<WarehouseInfo>> list() async {
    final rows = await db.customSelect(
      'SELECT id,name,aliases,address,is_default,is_active FROM warehouses ORDER BY is_default DESC,name COLLATE NOCASE',
    ).get();
    return rows.map((r) => WarehouseInfo(
      id: r.read<String>('id'),
      name: r.read<String>('name'),
      aliases: r.read<String>('aliases'),
      address: r.readNullable<String>('address'),
      isDefault: r.read<int>('is_default') == 1,
      isActive: r.read<int>('is_active') == 1,
    )).toList();
  }

  Future<String> activeId() async {
    final row = await (db.select(db.settingRows)
          ..where((s) => s.settingKey.equals('active_warehouse_id')))
        .getSingleOrNull();
    if (row != null) {
      final exists = await db.customSelect(
        'SELECT id FROM warehouses WHERE id=? AND is_active=1',
        variables: [Variable.withString(row.settingValue)],
      ).getSingleOrNull();
      if (exists != null) return row.settingValue;
    }
    return 'default-main-godown';
  }

  Future<WarehouseInfo?> active() async {
    final id = await activeId();
    final rows = await db.customSelect(
      'SELECT id,name,aliases,address,is_default,is_active FROM warehouses WHERE id=?',
      variables: [Variable.withString(id)],
    ).get();
    if (rows.isEmpty) return null;
    final r = rows.first;
    return WarehouseInfo(
      id: r.read<String>('id'), name: r.read<String>('name'),
      aliases: r.read<String>('aliases'), address: r.readNullable<String>('address'),
      isDefault: r.read<int>('is_default') == 1, isActive: r.read<int>('is_active') == 1,
    );
  }

  Future<String> create({required String name, String aliases = '', String? address}) async {
    final cleanName = name.trim();
    if (cleanName.isEmpty) throw ArgumentError('Godown name is required.');
    final id = newId();
    final now = DateTime.now();
    await db.transaction(() async {
      await db.customStatement(
        'INSERT INTO warehouses(id,name,aliases,address,is_default,is_active,created_at) VALUES(?,?,?,?,0,1,?)',
        [id, cleanName, aliases.trim(), (address ?? '').trim().isEmpty ? null : address!.trim(), now.millisecondsSinceEpoch],
      );
      await db.into(db.auditLogs).insert(AuditLogsCompanion.insert(
        id: newId(), entity: 'warehouse', entityId: id, action: 'CREATE',
        detail: Value('name=$cleanName'), createdAt: now,
      ));
    });
    return id;
  }

  Future<void> setActive(String id) async {
    await db.transaction(() async {
      final valid = await db.customSelect(
        'SELECT id,name FROM warehouses WHERE id=? AND is_active=1',
        variables: [Variable.withString(id)],
      ).getSingleOrNull();
      if (valid == null) throw StateError('Selected godown is not active.');
      await db.into(db.settingRows).insertOnConflictUpdate(
        SettingRowsCompanion.insert(settingKey: 'active_warehouse_id', settingValue: id),
      );
      await db.into(db.auditLogs).insert(AuditLogsCompanion.insert(
        id: newId(), entity: 'warehouse', entityId: id, action: 'ACTIVATE',
        detail: Value('name=${valid.read<String>('name')}'), createdAt: DateTime.now(),
      ));
    });
  }

  Future<List<WarehouseProductBalance>> products(String warehouseId) async {
    final rows = await db.customSelect('''
      SELECT p.id AS product_id,p.name AS product_name,p.base_unit AS base_unit,
        COALESCE(SUM(l.qty_base_milli),0) AS balance
      FROM warehouse_stock_ledger l JOIN products p ON p.id=l.product_id
      WHERE l.warehouse_id=? GROUP BY p.id HAVING balance != 0
      ORDER BY p.name COLLATE NOCASE
    ''', variables: [Variable.withString(warehouseId)]).get();
    return rows.map((r) => WarehouseProductBalance(
      productId: r.read<String>('product_id'),
      productName: r.read<String>('product_name'),
      baseUnit: r.read<String>('base_unit'),
      balanceMilli: r.read<int>('balance'),
    )).toList();
  }

  Future<List<WarehouseBatchBalance>> batches(String warehouseId, {String? productId}) async {
    final where = productId == null ? '' : ' AND b.product_id=?';
    final vars = <Variable>[Variable.withString(warehouseId)];
    if (productId != null) vars.add(Variable.withString(productId));
    final rows = await db.customSelect('''
      SELECT w.id AS warehouse_id,w.name AS warehouse_name,b.id AS batch_id,
        p.id AS product_id,p.name AS product_name,p.base_unit AS base_unit,
        b.batch_no AS batch_no,b.qty_received_milli AS qty_received,
        b.cost_total_paise AS cost_total,b.received_at AS received_at,
        b.expiry_date AS expiry_date,
        COALESCE(SUM(l.qty_base_milli),0) AS balance,
        s.name AS supplier_name
      FROM warehouse_stock_ledger l
      JOIN warehouses w ON w.id=l.warehouse_id
      JOIN batches b ON b.id=l.batch_id
      JOIN products p ON p.id=b.product_id
      LEFT JOIN transactions origin ON origin.id=(
        SELECT ol.txn_id FROM stock_ledger ol JOIN transactions ot ON ot.id=ol.txn_id
        WHERE ol.batch_id=b.id AND ol.qty_base_milli>0 AND ot.type='PURCHASE'
        ORDER BY ol.created_at,ol.rowid LIMIT 1
      )
      LEFT JOIN suppliers s ON s.id=origin.supplier_id
      WHERE l.warehouse_id=?$where
      GROUP BY b.id HAVING balance>0
      ORDER BY CASE WHEN b.expiry_date IS NULL THEN 1 ELSE 0 END,b.expiry_date,b.received_at
    ''', variables: vars).get();
    return rows.map((r) {
      final qtyReceived = r.read<int>('qty_received');
      final costTotal = r.read<int>('cost_total');
      final received = r.read<int>('received_at');
      final expiry = r.readNullable<int>('expiry_date');
      return WarehouseBatchBalance(
        warehouseId: r.read<String>('warehouse_id'),
        warehouseName: r.read<String>('warehouse_name'),
        batchId: r.read<String>('batch_id'),
        productId: r.read<String>('product_id'),
        productName: r.read<String>('product_name'),
        baseUnit: r.read<String>('base_unit'),
        batchNo: r.read<String>('batch_no'),
        balanceMilli: r.read<int>('balance'),
        costPerBaseUnitPaise: qtyReceived <= 0 ? 0 : (costTotal * 1000 + qtyReceived ~/ 2) ~/ qtyReceived,
        receivedAt: DateTime.fromMillisecondsSinceEpoch(received),
        expiryDate: expiry == null ? null : DateTime.fromMillisecondsSinceEpoch(expiry),
        supplierName: r.readNullable<String>('supplier_name'),
      );
    }).toList();
  }

  /// Moves a single original batch between locations. Batch and supplier
  /// provenance never change; the transfer is atomic and idempotent by [uuid].
  Future<void> transfer({
    required String uuid,
    required String fromWarehouseId,
    required String toWarehouseId,
    required String batchId,
    required int qtyBaseMilli,
    String? note,
  }) async {
    if (qtyBaseMilli <= 0) throw ArgumentError('Transfer quantity must be positive.');
    if (fromWarehouseId == toWarehouseId) throw ArgumentError('Choose two different godowns.');
    await db.transaction(() async {
      final existing = await db.customSelect(
        'SELECT from_warehouse_id,to_warehouse_id FROM warehouse_transfers WHERE id=?',
        variables: [Variable.withString(uuid)],
      ).getSingleOrNull();
      if (existing != null) {
        final line = await db.customSelect(
          'SELECT batch_id,qty_base_milli FROM warehouse_transfer_lines WHERE transfer_id=?',
          variables: [Variable.withString(uuid)],
        ).getSingleOrNull();
        if (existing.read<String>('from_warehouse_id') == fromWarehouseId &&
            existing.read<String>('to_warehouse_id') == toWarehouseId &&
            line != null && line.read<String>('batch_id') == batchId &&
            line.read<int>('qty_base_milli') == qtyBaseMilli) {
          return;
        }
        throw StateError('This transfer ID was already used for different details.');
      }
      final src = await db.customSelect(
        'SELECT id FROM warehouses WHERE id=? AND is_active=1',
        variables: [Variable.withString(fromWarehouseId)],
      ).getSingleOrNull();
      final dst = await db.customSelect(
        'SELECT id FROM warehouses WHERE id=? AND is_active=1',
        variables: [Variable.withString(toWarehouseId)],
      ).getSingleOrNull();
      if (src == null || dst == null) throw StateError('Source or destination godown is unavailable.');
      final batch = await db.customSelect(
        'SELECT product_id,qty_received_milli,cost_total_paise FROM batches WHERE id=?',
        variables: [Variable.withString(batchId)],
      ).getSingleOrNull();
      if (batch == null) throw StateError('Original stock lot was not found.');
      final sourceBalance = await db.customSelect(
        'SELECT COALESCE(SUM(qty_base_milli),0) AS balance FROM warehouse_stock_ledger WHERE warehouse_id=? AND batch_id=?',
        variables: [Variable.withString(fromWarehouseId), Variable.withString(batchId)],
      ).getSingle();
      final available = sourceBalance.read<int>('balance');
      if (available < qtyBaseMilli) throw StateError('Only $available milli-units are available in the source godown.');

      final lineId = newId();
      final now = DateTime.now().millisecondsSinceEpoch;
      final productId = batch.read<String>('product_id');
      final receivedQty = batch.read<int>('qty_received_milli');
      final costTotal = batch.read<int>('cost_total_paise');
      final value = receivedQty <= 0 ? 0 : (costTotal * qtyBaseMilli + receivedQty ~/ 2) ~/ receivedQty;
      await db.customStatement(
        'INSERT INTO warehouse_transfers(id,from_warehouse_id,to_warehouse_id,note,created_at) VALUES(?,?,?,?,?)',
        [uuid, fromWarehouseId, toWarehouseId, (note ?? '').trim(), now],
      );
      await db.customStatement(
        'INSERT INTO warehouse_transfer_lines(id,transfer_id,product_id,batch_id,qty_base_milli,unit_cost_paise) VALUES(?,?,?,?,?,?)',
        [lineId, uuid, productId, batchId, qtyBaseMilli, receivedQty <= 0 ? 0 : (costTotal * 1000 + receivedQty ~/ 2) ~/ receivedQty],
      );
      final fromName = (await db.customSelect('SELECT name FROM warehouses WHERE id=?',
        variables: [Variable.withString(fromWarehouseId)]).getSingle()).read<String>('name');
      final toName = (await db.customSelect('SELECT name FROM warehouses WHERE id=?',
        variables: [Variable.withString(toWarehouseId)]).getSingle()).read<String>('name');
      // The company-wide stock ledger records both sides (net zero); the
      // warehouse ledger records the same entries by location. This keeps
      // the existing movement history complete without changing total stock.
      final outId = newId();
      final inId = newId();
      await db.into(db.stockLedger).insert(StockLedgerCompanion.insert(
        id: outId, productId: productId, batchId: Value(batchId),
        movementType: 'TRANSFER_OUT', qtyBaseMilli: -qtyBaseMilli,
        valuePaise: Value(-value), note: Value('Transfer to $toName'),
        createdAt: DateTime.fromMillisecondsSinceEpoch(now),
      ));
      await db.into(db.stockLedger).insert(StockLedgerCompanion.insert(
        id: inId, productId: productId, batchId: Value(batchId),
        movementType: 'TRANSFER_IN', qtyBaseMilli: qtyBaseMilli,
        valuePaise: Value(value), note: Value('Transfer from $fromName'),
        createdAt: DateTime.fromMillisecondsSinceEpoch(now),
      ));
      await db.customStatement(
        'INSERT INTO warehouse_stock_ledger(id,warehouse_id,product_id,batch_id,transfer_id,transfer_line_id,movement_type,qty_base_milli,value_paise,note,created_at) VALUES(?,?,?,?,?,?,?,?,?,?,?)',
        [outId, fromWarehouseId, productId, batchId, uuid, lineId, 'TRANSFER_OUT', -qtyBaseMilli, -value, 'Transfer to $toName', now],
      );
      await db.customStatement(
        'INSERT INTO warehouse_stock_ledger(id,warehouse_id,product_id,batch_id,transfer_id,transfer_line_id,movement_type,qty_base_milli,value_paise,note,created_at) VALUES(?,?,?,?,?,?,?,?,?,?,?)',
        [inId, toWarehouseId, productId, batchId, uuid, lineId, 'TRANSFER_IN', qtyBaseMilli, value, 'Transfer from $fromName', now],
      );
      await db.into(db.auditLogs).insert(AuditLogsCompanion.insert(
        id: newId(), entity: 'warehouse_transfer', entityId: uuid,
        action: 'CREATE', detail: Value('from=$fromWarehouseId,to=$toWarehouseId,batch=$batchId,qty=$qtyBaseMilli'),
        createdAt: DateTime.fromMillisecondsSinceEpoch(now),
      ));
    });
  }
}

