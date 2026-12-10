import 'dart:convert';

import 'package:drift/drift.dart';

import '../core/utils/dates.dart';
import '../core/utils/ids.dart';
import '../core/utils/qty.dart';
import '../data/db/app_database.dart';
import '../domain/enums.dart';

/// Business rule violation. [code] is stable (for tests / UI), [message] is human readable.
class EngineException implements Exception {
  EngineException(this.code, this.message);
  final String code;
  final String message;
  @override
  String toString() => message;
}

class LineInput {
  const LineInput({
    required this.productId,
    required this.unitName,
    required this.unitFactorMilli,
    required this.qtyMilli,
    this.ratePaise = 0,
    this.gstBps = 0,
    this.batchNo,
    this.expiry,
    this.batchId,
  });

  final String productId;
  final String unitName;

  /// Base units in one [unitName], milli (1000 = same as base unit).
  final int unitFactorMilli;

  /// Quantity in [unitName] units, milli.
  final int qtyMilli;

  /// Paise per ONE [unitName].
  final int ratePaise;
  final int gstBps;

  /// Incoming stock only: batch label / expiry (local midnight of the last valid day).
  final String? batchNo;
  final DateTime? expiry;

  /// A source/origin batch selected for an exact return transaction.
  final String? batchId;
}

class PaymentInput {
  const PaymentInput(this.mode, this.amountPaise);
  final PayMode mode;
  final int amountPaise;
}

class PostRequest {
  const PostRequest({
    required this.uuid,
    required this.type,
    required this.lines,
    this.customerId,
    this.supplierId,
    this.discountPaise = 0,
    this.payments = const [],
    this.note,
    this.source = 'MANUAL',
    this.transcript,
    this.at,
    this.warehouseId,
  });

  /// Idempotency key. Posting the same uuid twice returns the first transaction.
  final String uuid;
  final TxnType type;
  final List<LineInput> lines;
  final String? customerId;
  final String? supplierId;
  final int discountPaise;
  final List<PaymentInput> payments;
  final String? note;
  final String source;
  final String? transcript;
  final DateTime? at;
  /// Location captured when the entry screen opened. Null uses the active godown.
  final String? warehouseId;
}

class PostResult {
  const PostResult(this.txn, this.duplicate);
  final Txn txn;
  final bool duplicate;
}

// ------------------------------------------------------------------ pure math

class MathLine {
  const MathLine(this.qtyMilli, this.ratePaise, this.gstBps);
  final int qtyMilli;
  final int ratePaise;
  final int gstBps;
}

class LineAmounts {
  const LineAmounts(this.gross, this.discount, this.tax);
  final int gross;
  final int discount;
  final int tax;
  int get taxable => gross - discount;
}

class Totals {
  const Totals(this.lines, this.subtotal, this.discount, this.tax, this.total);
  final List<LineAmounts> lines;
  final int subtotal;
  final int discount;
  final int tax;
  final int total;
}

class TxnMath {
  const TxnMath._();

  static int gross(int qtyMilli, int ratePaise) => (qtyMilli * ratePaise + 500) ~/ 1000;

  static Totals compute({
    required List<MathLine> lines,
    required int discountPaise,
    required bool pricesIncludeGst,
    required bool gstEnabled,
  }) {
    final gross = [for (final l in lines) TxnMath.gross(l.qtyMilli, l.ratePaise)];
    final subtotal = gross.fold<int>(0, (a, b) => a + b);
    final alloc = List<int>.filled(lines.length, 0);
    if (discountPaise > 0 && subtotal > 0 && lines.isNotEmpty) {
      var used = 0;
      for (var i = 0; i < lines.length - 1; i++) {
        alloc[i] = discountPaise * gross[i] ~/ subtotal;
        used += alloc[i];
      }
      alloc[lines.length - 1] = discountPaise - used;
      for (var i = 0; i < lines.length; i++) {
        if (alloc[i] > gross[i]) alloc[i] = gross[i];
      }
    }
    var tax = 0;
    var taxable = 0;
    var discount = 0;
    final out = <LineAmounts>[];
    for (var i = 0; i < lines.length; i++) {
      final bps = gstEnabled ? lines[i].gstBps : 0;
      final base = gross[i] - alloc[i];
      int t;
      if (bps == 0) {
        t = 0;
      } else if (pricesIncludeGst) {
        t = (base * bps * 2 + (10000 + bps)) ~/ (2 * (10000 + bps));
      } else {
        t = (base * bps + 5000) ~/ 10000;
      }
      out.add(LineAmounts(gross[i], alloc[i], t));
      tax += t;
      taxable += base;
      discount += alloc[i];
    }
    final total = taxable + (pricesIncludeGst ? 0 : tax);
    return Totals(out, subtotal, discount, tax, total);
  }
}

// ------------------------------------------------------------------ engine

class _Bal {
  _Bal(this.id, this.batchNo, this.expiry, this.qtyReceived, this.costTotal, this.balance, this.supplierId);
  final String id;
  final String batchNo;
  final DateTime? expiry;
  final int qtyReceived;
  final int costTotal;
  final int balance;
  final String? supplierId;
}

/// The ONLY code path that changes stock or money. Everything runs inside one SQLite
/// transaction: transaction row, items, stock-ledger rows, batches, payments, audit log.
class TransactionEngine {
  TransactionEngine(this.db);
  final AppDatabase db;

  Future<PostResult> post(PostRequest r) {
    return db.transaction<PostResult>(() async {
      // 1. idempotency: same uuid => return the original, write nothing.
      final existing = await (db.select(db.txns)..where((t) => t.id.equals(r.uuid)))
          .getSingleOrNull();
      if (existing != null) return PostResult(existing, true);
      final warehouseId = r.warehouseId ?? await _activeWarehouseId();
      final warehouse = await db.customSelect(
        'SELECT id FROM warehouses WHERE id=? AND is_active=1',
        variables: [Variable.withString(warehouseId)],
      ).getSingleOrNull();
      if (warehouse == null) {
        throw EngineException('GODOWN_MISSING', 'The selected godown is no longer active. Reopen the entry and choose an active godown.');
      }

      // 2. validation
      if (r.lines.isEmpty) {
        throw EngineException('NO_LINES', 'Add at least one item');
      }
      for (final l in r.lines) {
        if (l.qtyMilli <= 0) {
          throw EngineException('BAD_QTY', 'Quantity must be more than zero');
        }
        if (l.unitFactorMilli <= 0) {
          throw EngineException('BAD_UNIT', 'Invalid unit');
        }
        if (l.ratePaise < 0) {
          throw EngineException('BAD_RATE', 'Rate cannot be negative');
        }
        if (r.type.isMoney && l.ratePaise == 0) {
          throw EngineException('RATE_REQUIRED', 'Enter a rate for every item');
        }
      }
      if (r.discountPaise < 0) {
        throw EngineException('BAD_DISCOUNT', 'Discount cannot be negative');
      }
      final kind = r.type.partyKind;
      if (kind == PartyKind.customer && r.supplierId != null) {
        throw EngineException('BAD_PARTY', 'A customer is needed here, not a supplier');
      }
      if (kind == PartyKind.supplier && r.customerId != null) {
        throw EngineException('BAD_PARTY', 'A supplier is needed here, not a customer');
      }
      if (kind == null && (r.customerId != null || r.supplierId != null)) {
        throw EngineException('BAD_PARTY', 'This entry has no party');
      }
      final partyId = kind == PartyKind.customer
          ? r.customerId
          : kind == PartyKind.supplier
              ? r.supplierId
              : null;
      if (r.type == TxnType.saleReturn && r.customerId == null) {
        throw EngineException('RETURN_CUSTOMER_REQUIRED', 'Select the customer whose original sale is being returned');
      }
      if (r.type == TxnType.purchaseReturn && r.supplierId == null) {
        throw EngineException('RETURN_SUPPLIER_REQUIRED', 'Select the original supplier for this purchase return');
      }
      for (final line in r.lines) {
        if ((r.type == TxnType.saleReturn || r.type == TxnType.purchaseReturn) && line.batchId == null) {
          throw EngineException('RETURN_LOT_REQUIRED', 'Select the original batch/lot for every return line');
        }
      }
      if (partyId != null) {
        final ok = kind == PartyKind.customer
            ? await (db.select(db.customers)..where((c) => c.id.equals(partyId))).getSingleOrNull() != null
            : await (db.select(db.suppliers)..where((c) => c.id.equals(partyId))).getSingleOrNull() != null;
        if (!ok) throw EngineException('PARTY_NOT_FOUND', 'Party not found');
      }

      final settings = await _settings();
      final gstEnabled = settings['gst_enabled'] == '1';
      final includeGst = (settings['prices_include_gst'] ?? '1') == '1';
      final allowNegative = settings['allow_negative_stock'] == '1';

      // 3. products
      final ids = r.lines.map((l) => l.productId).toSet().toList();
      final prods = await (db.select(db.products)..where((p) => p.id.isIn(ids))).get();
      final byId = {for (final p in prods) p.id: p};
      for (final id in ids) {
        final p = byId[id];
        if (p == null) throw EngineException('PRODUCT_NOT_FOUND', 'Product not found');
        if (!p.isActive) {
          throw EngineException('PRODUCT_INACTIVE', '${p.name} is hidden/inactive');
        }
      }

      // 4. amounts
      final totals = TxnMath.compute(
        lines: [for (final l in r.lines) MathLine(l.qtyMilli, l.ratePaise, l.gstBps)],
        discountPaise: r.discountPaise,
        pricesIncludeGst: includeGst,
        gstEnabled: gstEnabled,
      );
      if (r.discountPaise > totals.subtotal) {
        throw EngineException('BAD_DISCOUNT', 'Discount is more than the bill amount');
      }

      // 5. payments
      var paid = 0;
      if (r.type.isMoney) {
        for (final p in r.payments) {
          if (p.amountPaise <= 0) {
            throw EngineException('BAD_PAYMENT', 'Payment amount must be more than zero');
          }
          paid += p.amountPaise;
        }
        if (paid > totals.total) {
          throw EngineException('OVERPAID', 'Payment is more than the bill total');
        }
        if (paid < totals.total && partyId == null) {
          throw EngineException(
              'PARTY_REQUIRED',
              kind == PartyKind.customer
                  ? 'Select a customer to keep the balance as credit (udhar)'
                  : 'Select a supplier to keep the balance as payable');
        }
      } else if (r.payments.isNotEmpty) {
        throw EngineException('BAD_PAYMENT', 'This entry cannot have payments');
      }

      final at = r.at ?? DateTime.now();
      final invoiceNo = await _nextInvoiceNo(r.type, at);

      // 6. transaction row
      await db.into(db.txns).insert(TxnsCompanion.insert(
            id: r.uuid,
            invoiceNo: invoiceNo,
            type: r.type.code,
            subtotalPaise: totals.subtotal,
            totalPaise: totals.total,
            createdAt: at,
            customerId: Value(kind == PartyKind.customer ? partyId : null),
            supplierId: Value(kind == PartyKind.supplier ? partyId : null),
            discountPaise: Value(totals.discount),
            taxPaise: Value(totals.tax),
            pricesIncludeGst: Value(includeGst),
            note: Value(r.note),
            source: Value(r.source),
            voiceTranscript: Value(r.transcript),
          ));
      await db.customStatement(
        'INSERT INTO txn_warehouse(txn_id,warehouse_id) VALUES(?,?)',
        [r.uuid, warehouseId],
      );

      // 7. items + stock movements
      for (var i = 0; i < r.lines.length; i++) {
        final l = r.lines[i];
        final p = byId[l.productId]!;
        final amt = totals.lines[i];
        final itemId = newId();
        final baseQty = Qty.toBase(l.qtyMilli, l.unitFactorMilli);
        if (baseQty <= 0) {
          throw EngineException('BAD_QTY', 'Quantity too small for ${p.name}');
        }
        String? batchNoForItem = l.batchNo;
        if (r.type.isIncoming) {
          batchNoForItem = (l.batchNo == null || l.batchNo!.trim().isEmpty)
              ? '$invoiceNo-${i + 1}'
              : l.batchNo!.trim();
        }
        await db.into(db.txnItems).insert(TxnItemsCompanion.insert(
              id: itemId,
              txnId: r.uuid,
              productId: p.id,
              productName: p.name,
              unitName: l.unitName,
              unitFactorMilli: l.unitFactorMilli,
              qtyMilli: l.qtyMilli,
              ratePaise: l.ratePaise,
              grossPaise: amt.gross,
              discountPaise: Value(amt.discount),
              taxPaise: Value(amt.tax),
              gstBps: Value(gstEnabled ? l.gstBps : 0),
              batchNo: Value(batchNoForItem),
            ));

        if (r.type.isIncoming) {
          await _receive(
            type: r.type,
            product: p,
            line: l,
            batchNo: batchNoForItem!,
            baseQty: baseQty,
            // cost excludes added GST when prices are exclusive
            costPaise: amt.taxable,
            txnId: r.uuid,
            itemId: itemId,
            at: at,
            customerId: r.customerId,
            warehouseId: warehouseId,
          );
        } else {
          await _consume(
            type: r.type,
            product: p,
            line: l,
            baseQty: baseQty,
            txnId: r.uuid,
            itemId: itemId,
            at: at,
            allowNegative: allowNegative,
            supplierId: r.supplierId,
            warehouseId: warehouseId,
          );
        }
      }

      // 8. payments (IN = shop receives, OUT = shop pays)
      if (r.type.isMoney) {
        final direction = r.type.paymentIn ? 'IN' : 'OUT';
        for (final p in r.payments) {
          await db.into(db.payments).insert(PaymentsCompanion.insert(
                id: newId(),
                direction: direction,
                mode: p.mode.code,
                amountPaise: p.amountPaise,
                createdAt: at,
                txnId: Value(r.uuid),
                customerId: Value(kind == PartyKind.customer ? partyId : null),
                supplierId: Value(kind == PartyKind.supplier ? partyId : null),
              ));
        }
      }

      // 9. audit
      await db.into(db.auditLogs).insert(AuditLogsCompanion.insert(
            id: newId(),
            entity: 'transaction',
            entityId: r.uuid,
            action: 'CREATE',
            createdAt: at,
            detail: Value(jsonEncode({
              'invoice': invoiceNo,
              'type': r.type.code,
              'total': totals.total,
              'paid': paid,
              'source': r.source,
            })),
          ));

      final row = await (db.select(db.txns)..where((t) => t.id.equals(r.uuid))).getSingle();
      return PostResult(row, false);
    });
  }

  /// Money received from / paid to a party outside of a bill (e.g. old udhar being cleared).
  Future<void> postPayment({
    required String uuid,
    required PartyKind kind,
    required String partyId,
    required PayMode mode,
    required int amountPaise,
    String? note,
    DateTime? at,
  }) {
    return db.transaction<void>(() async {
      final dup = await (db.select(db.payments)..where((p) => p.id.equals(uuid))).getSingleOrNull();
      if (dup != null) return;
      if (amountPaise <= 0) {
        throw EngineException('BAD_PAYMENT', 'Amount must be more than zero');
      }
      final exists = kind == PartyKind.customer
          ? await (db.select(db.customers)..where((c) => c.id.equals(partyId))).getSingleOrNull() != null
          : await (db.select(db.suppliers)..where((c) => c.id.equals(partyId))).getSingleOrNull() != null;
      if (!exists) throw EngineException('PARTY_NOT_FOUND', 'Party not found');
      final when = at ?? DateTime.now();
      // customer pays us = IN, we pay supplier = OUT
      final direction = kind == PartyKind.customer ? 'IN' : 'OUT';
      await db.into(db.payments).insert(PaymentsCompanion.insert(
            id: uuid,
            direction: direction,
            mode: mode.code,
            amountPaise: amountPaise,
            createdAt: when,
            note: Value(note),
            customerId: Value(kind == PartyKind.customer ? partyId : null),
            supplierId: Value(kind == PartyKind.supplier ? partyId : null),
          ));
      await db.into(db.auditLogs).insert(AuditLogsCompanion.insert(
            id: newId(),
            entity: 'payment',
            entityId: uuid,
            action: 'CREATE',
            createdAt: when,
            detail: Value(jsonEncode({'kind': kind.name, 'party': partyId, 'amount': amountPaise})),
          ));
    });
  }

  // ---------------------------------------------------------------- helpers

  Future<String> _activeWarehouseId() async {
    final row = await (db.select(db.settingRows)
          ..where((s) => s.settingKey.equals('active_warehouse_id')))
        .getSingleOrNull();
    final candidate = row?.settingValue;
    if (candidate != null) {
      final found = await db.customSelect(
        'SELECT id FROM warehouses WHERE id=? AND is_active=1',
        variables: [Variable.withString(candidate)],
      ).getSingleOrNull();
      if (found != null) return candidate;
    }
    const fallback = 'default-main-godown';
    final exists = await db.customSelect(
      'SELECT id FROM warehouses WHERE id=? AND is_active=1',
      variables: [Variable.withString(fallback)],
    ).getSingleOrNull();
    if (exists == null) throw EngineException('GODOWN_MISSING', 'Create or activate a godown before recording stock.');
    return fallback;
  }

  Future<void> _insertStockMovement({
    required String id,
    required String warehouseId,
    required String productId,
    required String movementType,
    required int qtyBaseMilli,
    required DateTime at,
    required int valuePaise,
    String? batchId,
    String? txnId,
    String? txnItemId,
    String? note,
  }) async {
    await db.into(db.stockLedger).insert(StockLedgerCompanion.insert(
      id: id,
      productId: productId,
      movementType: movementType,
      qtyBaseMilli: qtyBaseMilli,
      createdAt: at,
      batchId: Value(batchId),
      txnId: Value(txnId),
      txnItemId: Value(txnItemId),
      valuePaise: Value(valuePaise),
      note: Value(note),
    ));
    await db.customStatement(
      'INSERT INTO warehouse_stock_ledger(id,source_ledger_id,warehouse_id,product_id,batch_id,txn_id,txn_item_id,movement_type,qty_base_milli,value_paise,note,created_at) VALUES(?,?,?,?,?,?,?,?,?,?,?,?)',
      [id, id, warehouseId, productId, batchId, txnId, txnItemId, movementType,
        qtyBaseMilli, valuePaise, note, at.millisecondsSinceEpoch],
    );
  }

  Future<Map<String, String>> _settings() async {
    final rows = await db.select(db.settingRows).get();
    return {for (final r in rows) r.settingKey: r.settingValue};
  }

  Future<String> _nextInvoiceNo(TxnType type, DateTime at) async {
    final fy = Fmt.fy(at);
    final key = 'seq_${type.prefix}_$fy';
    final row = await (db.select(db.settingRows)..where((s) => s.settingKey.equals(key)))
        .getSingleOrNull();
    final next = (int.tryParse(row?.settingValue ?? '0') ?? 0) + 1;
    await db.into(db.settingRows).insertOnConflictUpdate(
        SettingRowsCompanion.insert(settingKey: key, settingValue: '$next'));
    return '${type.prefix}-$fy-${next.toString().padLeft(5, '0')}';
  }

  /// Remaining lots. Sales use FEFO (earliest valid expiry first), with FIFO as
  /// the deterministic tie-breaker and for non-expiry stock. Other movements use FIFO.
  Future<List<_Bal>> _balances(String productId, {required String warehouseId, bool fefo = false}) async {
    final order = fefo
        ? 'CASE WHEN b.expiry_date IS NULL THEN 1 ELSE 0 END, b.expiry_date ASC, b.received_at ASC, b.rowid ASC'
        : 'b.received_at ASC, b.rowid ASC';
    final rows = await db.customSelect(
      'SELECT b.id AS id, b.batch_no AS batch_no, b.expiry_date AS expiry_date, '
      'b.qty_received_milli AS qty_received, b.cost_total_paise AS cost_total, '
      'source_txn.supplier_id AS supplier_id, '
      'COALESCE(SUM(l.qty_base_milli), 0) AS bal '
      'FROM batches b LEFT JOIN warehouse_stock_ledger l ON l.batch_id = b.id AND l.warehouse_id = ? '
      'LEFT JOIN transactions source_txn ON source_txn.id = ('
      "SELECT origin.txn_id FROM stock_ledger origin JOIN transactions tx ON tx.id = origin.txn_id "
      "WHERE origin.batch_id = b.id AND origin.qty_base_milli > 0 AND tx.type = 'PURCHASE' "
      'ORDER BY origin.created_at ASC, origin.rowid ASC LIMIT 1) '
      'WHERE b.product_id = ? GROUP BY b.id HAVING bal > 0 '
      'ORDER BY $order',
      variables: [Variable.withString(warehouseId), Variable.withString(productId)],
    ).get();
    return [
      for (final r in rows)
        _Bal(
          r.read<String>('id'),
          r.read<String>('batch_no'),
          r.readNullable<DateTime>('expiry_date'),
          r.read<int>('qty_received'),
          r.read<int>('cost_total'),
          r.read<int>('bal'),
          r.readNullable<String>('supplier_id'),
        )
    ];
  }

  /// Weighted-average purchase cost for [baseQty] of a product (used for returns/adjustments in).
  Future<int> _avgCost(String productId, int baseQty) async {
    final r = await db.customSelect(
      'SELECT COALESCE(SUM(cost_total_paise), 0) AS c, COALESCE(SUM(qty_received_milli), 0) AS q '
      "FROM batches WHERE product_id = ? AND source IN ('PURCHASE', 'OPENING')",
      variables: [Variable.withString(productId)],
    ).getSingle();
    final c = r.read<int>('c');
    final q = r.read<int>('q');
    if (q <= 0) return 0;
    return (c * baseQty + q ~/ 2) ~/ q;
  }

  /// Returns the quantity of one original batch that this customer may still
  /// return. Historical unlinked SALE_RETURN rows from older app versions are
  /// allocated to the customer's oldest sold lots first.
  Future<int> _returnableQtyForSaleBatch({
    required String productId,
    required String customerId,
    required String batchId,
  }) async {
    final rows = await db.customSelect("""
      WITH sold AS (
        SELECT l.batch_id AS batch_id, SUM(-l.qty_base_milli) AS sold_qty,
          MIN(t.created_at) AS sale_at
        FROM stock_ledger l JOIN transactions t ON t.id = l.txn_id
        WHERE l.product_id = ? AND l.movement_type = 'SALE'
          AND l.qty_base_milli < 0 AND l.batch_id IS NOT NULL
          AND t.customer_id = ?
        GROUP BY l.batch_id
      ), returned AS (
        SELECT l.batch_id AS batch_id, SUM(l.qty_base_milli) AS returned_qty
        FROM stock_ledger l JOIN transactions t ON t.id = l.txn_id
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
      ), legacy AS (
        SELECT COALESCE(SUM(l.qty_base_milli), 0) AS qty
        FROM stock_ledger l JOIN transactions t ON t.id = l.txn_id
        WHERE l.product_id = ? AND l.movement_type = 'SALE_RETURN'
          AND l.qty_base_milli > 0 AND t.customer_id = ?
          AND NOT EXISTS (
            SELECT 1 FROM stock_ledger s JOIN transactions st ON st.id = s.txn_id
            WHERE s.batch_id = l.batch_id AND s.product_id = l.product_id
              AND s.movement_type = 'SALE' AND st.customer_id = ?
              AND (s.created_at < l.created_at
                OR (s.created_at = l.created_at AND s.rowid < l.rowid))
          )
      )
      SELECT sold.batch_id, sold.sold_qty,
        COALESCE(returned.returned_qty, 0) AS returned_qty,
        legacy.qty AS legacy_qty
      FROM sold
      JOIN batches b ON b.id = sold.batch_id
      LEFT JOIN returned ON returned.batch_id = sold.batch_id
      CROSS JOIN legacy
      ORDER BY sold.sale_at ASC, b.received_at ASC, b.rowid ASC
    """, variables: [
      Variable.withString(productId),
      Variable.withString(customerId),
      Variable.withString(productId),
      Variable.withString(customerId),
      Variable.withString(productId),
      Variable.withString(customerId),
      Variable.withString(customerId),
    ]).get();

    var legacyRemaining = rows.isEmpty ? 0 : rows.first.read<int>('legacy_qty');
    for (final row in rows) {
      final sold = row.read<int>('sold_qty');
      final returned = row.read<int>('returned_qty');
      final afterLinked = (sold - returned).clamp(0, sold).toInt();
      final legacyAllocated = afterLinked < legacyRemaining ? afterLinked : legacyRemaining;
      legacyRemaining -= legacyAllocated;
      final remaining = afterLinked - legacyAllocated;
      if (row.read<String>('batch_id') == batchId) return remaining;
    }
    return 0;
  }

  Future<void> _receive({
    required TxnType type,
    required Product product,
    required LineInput line,
    required String batchNo,
    required int baseQty,
    required int costPaise,
    required String txnId,
    required String itemId,
    required DateTime at,
    required String? customerId,
    required String warehouseId,
  }) async {
    if (type == TxnType.saleReturn) {
      final originalBatchId = line.batchId;
      if (customerId == null || originalBatchId == null) {
        throw EngineException('RETURN_LOT_REQUIRED', 'Choose the original customer sale lot');
      }
      final returnable = await _returnableQtyForSaleBatch(
        productId: product.id,
        customerId: customerId,
        batchId: originalBatchId,
      );
      if (baseQty > returnable) {
        throw EngineException(
          'SALE_RETURN_QTY',
          '${product.name}: this customer can return only ${Qty.format(returnable)} ${product.baseUnit} from the selected original lot',
        );
      }
      final original = await (db.select(db.batches)
            ..where((b) => b.id.equals(originalBatchId) & b.productId.equals(product.id)))
          .getSingleOrNull();
      if (original == null) {
        throw EngineException('RETURN_LOT_NOT_FOUND', 'The original sale lot no longer exists');
      }
      final restoredCost = original.qtyReceivedMilli <= 0
          ? 0
          : (original.costTotalPaise * baseQty + original.qtyReceivedMilli ~/ 2) ~/ original.qtyReceivedMilli;
      await _insertStockMovement(
        id: newId(), warehouseId: warehouseId, productId: product.id,
        movementType: type.code, qtyBaseMilli: baseQty, at: at,
        batchId: originalBatchId, txnId: txnId, txnItemId: itemId,
        valuePaise: restoredCost,
      );
      return;
    }

    var cost = costPaise;
    if (type == TxnType.adjustIn) {
      cost = await _avgCost(product.id, baseQty);
    }
    final batchId = newId();
    await db.into(db.batches).insert(BatchesCompanion.insert(
          id: batchId,
          productId: product.id,
          batchNo: batchNo,
          receivedAt: at,
          qtyReceivedMilli: baseQty,
          costTotalPaise: cost,
          expiryDate: Value(line.expiry),
          source: Value(type.code),
        ));
    await _insertStockMovement(
      id: newId(), warehouseId: warehouseId, productId: product.id,
      movementType: type.code, qtyBaseMilli: baseQty, at: at,
      batchId: batchId, txnId: txnId, txnItemId: itemId, valuePaise: cost,
    );
  }

  Future<void> _consume({
    required TxnType type,
    required Product product,
    required LineInput line,
    required int baseQty,
    required String txnId,
    required String itemId,
    required DateTime at,
    required bool allowNegative,
    required String? supplierId,
    required String warehouseId,
  }) async {
    final today = Fmt.startOfDay(at);
    var bals = await _balances(product.id, warehouseId: warehouseId, fefo: type == TxnType.sale);
    // A purchase return must remove stock originally purchased from this exact supplier.
    // Never silently send another supplier's lot back.
    if (type == TxnType.purchaseReturn) {
      bals = bals.where((b) => b.supplierId == supplierId).toList();
    }
    if (line.batchId != null) {
      bals = bals.where((b) => b.id == line.batchId).toList();
    }
    bool isExpired(_Bal b) => b.expiry != null && b.expiry!.isBefore(today);
    final totalWithStock = bals.fold<int>(0, (s, b) => s + b.balance);
    final eligible = bals.where((b) {
      switch (type) {
        case TxnType.sale:
        case TxnType.adjustOut:
          return !isExpired(b);
        case TxnType.expired:
          return isExpired(b);
        default:
          return true;
      }
    }).toList();
    final available = eligible.fold<int>(0, (s, b) => s + b.balance);

    var remaining = baseQty;
    for (final b in eligible) {
      if (remaining == 0) break;
      final take = remaining < b.balance ? remaining : b.balance;
      final value = b.qtyReceived <= 0
          ? 0
          : (b.costTotal * take + b.qtyReceived ~/ 2) ~/ b.qtyReceived;
      await _insertStockMovement(
        id: newId(), warehouseId: warehouseId, productId: product.id,
        movementType: type.code, qtyBaseMilli: -take, at: at,
        batchId: b.id, txnId: txnId, txnItemId: itemId, valuePaise: -value,
      );
      remaining -= take;
    }
    if (remaining > 0) {
      final canGoNegative = allowNegative &&
          (type == TxnType.sale || type == TxnType.adjustOut || type == TxnType.damage) &&
          line.batchId == null;
      if (!canGoNegative) {
        final expiredOnly = type == TxnType.sale && available == 0 && totalWithStock > 0;
        if (type == TxnType.expired) {
          throw EngineException('NO_EXPIRED_STOCK',
              'No expired stock found for ${product.name}');
        }
        if (type == TxnType.purchaseReturn) {
          throw EngineException(
            'SUPPLIER_LOT_STOCK',
            '${product.name}: this supplier does not have enough remaining stock in its original purchase lots to return',
          );
        }
        throw EngineException(
            expiredOnly ? 'ONLY_EXPIRED_STOCK' : 'INSUFFICIENT_STOCK',
            expiredOnly
                ? '${product.name}: only expired stock is left, it cannot be sold'
                : '${product.name}: only ${Qty.format(available)} ${product.baseUnit} in stock, '
                    'need ${Qty.format(baseQty)} ${product.baseUnit}');
      }
      // Negative stock is allowed by the owner: record it without a batch, zero cost.
      await _insertStockMovement(
        id: newId(), warehouseId: warehouseId, productId: product.id,
        movementType: type.code, qtyBaseMilli: -remaining, at: at,
        txnId: txnId, txnItemId: itemId, valuePaise: 0,
        note: 'NEGATIVE_STOCK',
      );
    }
  }
}
