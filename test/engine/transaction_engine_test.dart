import 'package:drift/drift.dart' hide isNull, isNotNull;
import 'package:flutter_test/flutter_test.dart';
import 'package:nonentity/application/transaction_engine.dart';
import 'package:nonentity/core/utils/ids.dart';
import 'package:nonentity/data/db/app_database.dart';
import 'package:nonentity/data/repositories/report_repository.dart';
import 'package:nonentity/data/repositories/product_repository.dart';
import 'package:nonentity/data/repositories/settings_repository.dart';
import 'package:nonentity/domain/enums.dart';
import 'package:nonentity/domain/models.dart';

import '../support/helpers.dart';

void main() {
  late AppDatabase db;
  late TransactionEngine engine;

  setUp(() {
    db = memoryDb();
    engine = TransactionEngine(db);
  });
  tearDown(() => db.close());

  Future<PostResult> sellBags(String pid, int bags,
      {String? customerId, List<PaymentInput>? pay, String? uuid, int discount = 0}) {
    final total = bags * 30000 - discount;
    return engine.post(PostRequest(
      uuid: uuid ?? newId(),
      type: TxnType.sale,
      customerId: customerId,
      discountPaise: discount,
      lines: [bagLine(pid, bags: bags)],
      payments: pay ?? [PaymentInput(PayMode.cash, total)],
    ));
  }

  group('purchase and sale', () {
    test('purchase adds stock through the ledger, in base units', () async {
      final pid = await addUrea(db);
      final r = await buyBags(engine, pid, 10);
      expect(r.duplicate, isFalse);
      expect(r.txn.totalPaise, 266000);
      expect(await stockOf(db, pid), 500000); // 10 bags x 50 kg
    });

    test('sale reduces stock, invoice numbers run in sequence', () async {
      final pid = await addUrea(db);
      await buyBags(engine, pid, 10);
      final a = await sellBags(pid, 3);
      final b = await sellBags(pid, 1);
      expect(await stockOf(db, pid), 300000); // 6 bags left
      expect(a.txn.invoiceNo.endsWith('-00001'), isTrue);
      expect(b.txn.invoiceNo.endsWith('-00002'), isTrue);
      expect(a.txn.invoiceNo.startsWith('INV-'), isTrue);
    });

    test('unit conversion: selling 2.5 kg takes 2.5 kg from a 50 kg bag batch', () async {
      final pid = await addUrea(db);
      await buyBags(engine, pid, 1);
      await engine.post(PostRequest(
        uuid: newId(),
        type: TxnType.sale,
        lines: [LineInput(productId: pid, unitName: 'kg', unitFactorMilli: 1000, qtyMilli: 2500, ratePaise: 600)],
        payments: [const PaymentInput(PayMode.cash, 1500)],
      ));
      expect(await stockOf(db, pid), 50000 - 2500);
    });

    test('profit uses the cost of the batch that was sold (FIFO)', () async {
      final pid = await addUrea(db);
      await buyBags(engine, pid, 10); // 10 bags at 266.00
      await sellBags(pid, 3); // sold at 300.00
      final p = await ReportRepository(db).profit(DateRange.today());
      expect(p.revenuePaise, 90000);
      expect(p.costPaise, 79800); // 3 x 266
      expect(p.profitPaise, 10200);
    });

    test('FIFO: the oldest batch is used first, cost follows the batch', () async {
      final pid = await addUrea(db);
      await buyBags(engine, pid, 2, ratePaise: 26000); // older, cheaper
      await buyBags(engine, pid, 2, ratePaise: 28000);
      await sellBags(pid, 3);
      final rows = await (db.select(db.stockLedger)
            ..where((l) => l.movementType.equals('SALE')))
          .get();
      final cost = rows.fold<int>(0, (a, r) => a - r.valuePaise);
      expect(cost, 2 * 26000 + 1 * 28000);
    });

    test('FEFO sale consumes the earliest unexpired expiry before a newer expiry', () async {
      final pid = await addUrea(db);
      final soon = DateTime.now().add(const Duration(days: 30));
      final later = DateTime.now().add(const Duration(days: 120));
      await buyBags(engine, pid, 2, expiry: later, batchNo: 'LATER');
      await buyBags(engine, pid, 2, expiry: soon, batchNo: 'SOON');

      await sellBags(pid, 1);
      final sale = await (db.select(db.stockLedger)
            ..where((l) => l.movementType.equals('SALE')))
          .get();
      expect(sale, hasLength(1));
      final used = await (db.select(db.batches)..where((b) => b.id.equals(sale.single.batchId!))).getSingle();
      expect(used.batchNo, 'SOON');
    });
  });

  group('stock rules', () {
    test('insufficient stock is rejected and nothing is written', () async {
      final pid = await addUrea(db);
      await buyBags(engine, pid, 1);
      await expectLater(
        sellBags(pid, 2),
        throwsA(isA<EngineException>().having((e) => e.code, 'code', 'INSUFFICIENT_STOCK')),
      );
      expect(await stockOf(db, pid), 50000);
      final sales = await (db.select(db.txns)..where((t) => t.type.equals('SALE'))).get();
      expect(sales, isEmpty);
    });

    test('negative stock is only possible when the owner switched it on', () async {
      final pid = await addUrea(db);
      await buyBags(engine, pid, 1);
      await setSetting(db, SettingKeys.allowNegativeStock, '1');
      await sellBags(pid, 2);
      expect(await stockOf(db, pid), -50000);
      final neg = await (db.select(db.stockLedger)..where((l) => l.note.equals('NEGATIVE_STOCK'))).get();
      expect(neg, hasLength(1));
    });

    test('stock adjustment in/out, damage and opening stock all go through the ledger', () async {
      final pid = await addUrea(db);
      Future<void> run(TxnType t, int kg) => engine.post(PostRequest(
            uuid: newId(),
            type: t,
            lines: [LineInput(productId: pid, unitName: 'kg', unitFactorMilli: 1000, qtyMilli: kg * 1000)],
          ));
      await run(TxnType.opening, 100);
      await run(TxnType.adjustOut, 5);
      await run(TxnType.damage, 10);
      await run(TxnType.adjustIn, 3);
      expect(await stockOf(db, pid), (100 - 5 - 10 + 3) * 1000);
      final moves = await db.select(db.stockLedger).get();
      expect(moves.map((m) => m.movementType), containsAll(['OPENING', 'ADJUST_OUT', 'DAMAGE', 'ADJUST_IN']));
    });

    test('stock is never stored as an editable number', () {
      final cols = db.products.$columns.map((c) => c.$name).toList();
      expect(cols.any((n) => n.contains('stock') && !n.contains('low')), isFalse);
    });

    test('batch expiry: expired batches are skipped by sales and can be written off', () async {
      final pid = await addUrea(db);
      final yesterday = DateTime.now().subtract(const Duration(days: 2));
      final nextYear = DateTime.now().add(const Duration(days: 365));
      await buyBags(engine, pid, 2, expiry: DateTime(yesterday.year, yesterday.month, yesterday.day), batchNo: 'OLD');
      await buyBags(engine, pid, 2, expiry: DateTime(nextYear.year, nextYear.month, nextYear.day), batchNo: 'NEW');
      expect(await stockOf(db, pid), 200000);

      // 3 bags: only the 2 non-expired bags can be sold
      await expectLater(sellBags(pid, 3), throwsA(isA<EngineException>()));
      await sellBags(pid, 2);
      expect(await stockOf(db, pid), 100000); // the expired 2 bags remain

      // only expired stock is left now: a sale is refused with a clear reason
      await expectLater(
        sellBags(pid, 1),
        throwsA(isA<EngineException>().having((e) => e.code, 'code', 'ONLY_EXPIRED_STOCK')),
      );

      // write the expired batch off
      await engine.post(PostRequest(
        uuid: newId(),
        type: TxnType.expired,
        lines: [LineInput(productId: pid, unitName: 'Bag', unitFactorMilli: 50000, qtyMilli: 2000)],
      ));
      expect(await stockOf(db, pid), 0);
    });
  });

  group('money', () {
    test('cash sale leaves no balance', () async {
      final pid = await addUrea(db);
      await buyBags(engine, pid, 5);
      final cid = await addCustomer(db);
      await sellBags(pid, 1, customerId: cid);
      expect(await balanceOf(db, PartyKind.customer, cid), 0);
    });

    test('credit (udhar) sale: balance equals the bill, later payment clears it', () async {
      final pid = await addUrea(db);
      await buyBags(engine, pid, 5);
      final cid = await addCustomer(db);
      await sellBags(pid, 2, customerId: cid, pay: const []);
      expect(await balanceOf(db, PartyKind.customer, cid), 60000);
      await engine.postPayment(uuid: newId(), kind: PartyKind.customer, partyId: cid, mode: PayMode.upi, amountPaise: 60000);
      expect(await balanceOf(db, PartyKind.customer, cid), 0);
    });

    test('partial payment keeps only the unpaid part as udhar', () async {
      final pid = await addUrea(db);
      await buyBags(engine, pid, 5);
      final cid = await addCustomer(db);
      await sellBags(pid, 2, customerId: cid, pay: [const PaymentInput(PayMode.cash, 20000)]);
      expect(await balanceOf(db, PartyKind.customer, cid), 40000);
    });

    test('credit without a customer is refused', () async {
      final pid = await addUrea(db);
      await buyBags(engine, pid, 5);
      await expectLater(
        sellBags(pid, 1, pay: const []),
        throwsA(isA<EngineException>().having((e) => e.code, 'code', 'PARTY_REQUIRED')),
      );
    });

    test('overpayment is refused', () async {
      final pid = await addUrea(db);
      await buyBags(engine, pid, 5);
      await expectLater(
        sellBags(pid, 1, pay: [const PaymentInput(PayMode.cash, 30001)]),
        throwsA(isA<EngineException>().having((e) => e.code, 'code', 'OVERPAID')),
      );
    });

    test('a sale needs a rate on every line', () async {
      final pid = await addUrea(db);
      await buyBags(engine, pid, 5);
      await expectLater(
        engine.post(PostRequest(uuid: newId(), type: TxnType.sale, lines: [bagLine(pid, ratePaise: 0)])),
        throwsA(isA<EngineException>().having((e) => e.code, 'code', 'RATE_REQUIRED')),
      );
    });

    test('supplier credit purchase creates a payable and paying it clears it', () async {
      final pid = await addUrea(db);
      final sid = await addSupplier(db);
      await buyBags(engine, pid, 4, supplierId: sid, pay: [const PaymentInput(PayMode.cash, 50000)]);
      expect(await balanceOf(db, PartyKind.supplier, sid), 4 * 26600 - 50000);
      await engine.postPayment(
          uuid: newId(), kind: PartyKind.supplier, partyId: sid, mode: PayMode.bank, amountPaise: 4 * 26600 - 50000);
      expect(await balanceOf(db, PartyKind.supplier, sid), 0);
    });
  });

  group('returns', () {
    test('sales return puts stock back and reduces the customer balance', () async {
      final pid = await addUrea(db);
      await buyBags(engine, pid, 5);
      final cid = await addCustomer(db);
      final sale = await sellBags(pid, 2, customerId: cid, pay: const []); // 600 udhar
      final soldLot = await (db.select(db.stockLedger)
            ..where((l) => l.txnId.equals(sale.txn.id) & l.movementType.equals('SALE')))
          .getSingle();
      await engine.post(PostRequest(
        uuid: newId(),
        type: TxnType.saleReturn,
        customerId: cid,
        lines: [bagLine(pid, bags: 1, batchId: soldLot.batchId)],
        payments: const [], // no cash refund: adjusts the account
      ));
      expect(await stockOf(db, pid), 4 * 50000);
      expect(await balanceOf(db, PartyKind.customer, cid), 30000);
      final returnableLots = await ProductRepository(db).getSaleReturnBatches(cid, pid);
      expect(returnableLots, hasLength(1));
      expect(returnableLots.single.returnableMilli, 50000);
    });

    test('sales return restores stock to the exact original supplier batch', () async {
      final pid = await addUrea(db);
      final supplierA = await addSupplier(db, 'Supplier A');
      final supplierB = await addSupplier(db, 'Supplier B');
      await buyBags(engine, pid, 1, supplierId: supplierA, batchNo: 'A-LOT');
      await buyBags(engine, pid, 1, supplierId: supplierB, batchNo: 'B-LOT');
      final customer = await addCustomer(db, 'Ramesh');
      final sale = await sellBags(pid, 1, customerId: customer, pay: const []);
      final soldMovement = await (db.select(db.stockLedger)
            ..where((l) => l.txnId.equals(sale.txn.id) & l.movementType.equals('SALE')))
          .getSingle();
      expect(soldMovement.batchId, isNotNull);
      final sourceLotId = soldMovement.batchId!;

      await engine.post(PostRequest(
        uuid: newId(),
        type: TxnType.saleReturn,
        customerId: customer,
        lines: [bagLine(pid, bags: 1, batchId: sourceLotId)],
        payments: const [],
      ));
      final returned = await (db.select(db.stockLedger)
            ..where((l) => l.movementType.equals('SALE_RETURN')))
          .getSingle();
      expect(returned.batchId, sourceLotId);
      final lots = await ProductRepository(db).getSupplierBatches(supplierA);
      expect(lots.single.id, sourceLotId);
      expect(lots.single.balanceMilli, 50000);
      // The sale consumes the oldest FEFO/FIFO lot (Supplier A here). The
      // untouched Supplier B lot must remain available, not disappear.
      final untouchedSupplierLots = await ProductRepository(db).getSupplierBatches(supplierB);
      expect(untouchedSupplierLots, hasLength(1));
      expect(untouchedSupplierLots.single.balanceMilli, 50000);
    });

    test('legacy unlinked sale returns reduce the oldest lot returnable quantity', () async {
      final pid = await addUrea(db);
      await buyBags(engine, pid, 2, batchNo: 'OLDER');
      final customer = await addCustomer(db, 'Ramesh');
      final sale = await sellBags(pid, 2, customerId: customer, pay: const []);
      final soldMovement = await (db.select(db.stockLedger)
            ..where((l) => l.txnId.equals(sale.txn.id) & l.movementType.equals('SALE')))
          .getSingle();
      // Simulate one historical return created by the older app as a new batch.
      await db.into(db.batches).insert(BatchesCompanion.insert(
        id: newId(), productId: pid, batchNo: 'OLD-RETURN', receivedAt: DateTime.now(),
        qtyReceivedMilli: 50000, costTotalPaise: 26600,
        source: const Value('SALE_RETURN'),
      ));
      final oldBatch = await (db.select(db.batches)..where((b) => b.batchNo.equals('OLD-RETURN'))).getSingle();
      final legacyTxnId = newId();
      await db.into(db.txns).insert(TxnsCompanion.insert(
        id: legacyTxnId,
        invoiceNo: 'SRN-LEGACY-${legacyTxnId.substring(0, 8)}',
        type: TxnType.saleReturn.code,
        subtotalPaise: 0,
        totalPaise: 0,
        createdAt: DateTime.now(),
        customerId: Value(customer),
      ));
      await db.into(db.stockLedger).insert(StockLedgerCompanion.insert(
        id: newId(), productId: pid, movementType: 'SALE_RETURN', qtyBaseMilli: 50000,
        createdAt: DateTime.now(), batchId: Value(oldBatch.id), txnId: Value(legacyTxnId),
      ));
      final lots = await ProductRepository(db).getSaleReturnBatches(customer, pid);
      expect(lots, hasLength(1));
      expect(lots.single.id, soldMovement.batchId);
      expect(lots.single.returnableMilli, 50000);
    });

    test('a legacy return batch sold later is not mistaken for a second legacy return', () async {
      final pid = await addUrea(db);
      final supplier = await addSupplier(db, 'Original Supplier');
      final customer = await addCustomer(db, 'Ramesh');
      await buyBags(engine, pid, 2, supplierId: supplier, batchNo: 'ORIGINAL');
      final firstSale = await sellBags(pid, 2, customerId: customer, pay: const []);
      final originalSaleLot = await (db.select(db.stockLedger)
            ..where((l) => l.txnId.equals(firstSale.txn.id) & l.movementType.equals('SALE')))
          .getSingle();

      // Simulate the old app: create a new SALE_RETURN batch with no link to
      // the original sold batch. It must reduce the first sale's returnable qty.
      final legacyAt = DateTime.now().add(const Duration(seconds: 1));
      final legacyBatchId = newId();
      await db.into(db.batches).insert(BatchesCompanion.insert(
        id: legacyBatchId,
        productId: pid,
        batchNo: 'OLD-RETURN',
        receivedAt: legacyAt,
        qtyReceivedMilli: 50000,
        costTotalPaise: 26600,
        source: const Value('SALE_RETURN'),
      ));
      final legacyTxnId = newId();
      await db.into(db.txns).insert(TxnsCompanion.insert(
        id: legacyTxnId,
        invoiceNo: 'SRN-LEGACY-${legacyTxnId.substring(0, 8)}',
        type: TxnType.saleReturn.code,
        subtotalPaise: 0,
        totalPaise: 0,
        createdAt: legacyAt,
        customerId: Value(customer),
      ));
      final legacyLedgerId = newId();
      await db.into(db.stockLedger).insert(StockLedgerCompanion.insert(
        id: legacyLedgerId, productId: pid, movementType: 'SALE_RETURN', qtyBaseMilli: 50000,
        createdAt: legacyAt, batchId: Value(legacyBatchId), txnId: Value(legacyTxnId),
      ));
      // The v3 migration backfills every historical stock_ledger row into the
      // default godown. Mirror that migrated row here because this test inserts
      // a simulated legacy record after the in-memory database has been opened.
      await db.customStatement(
        'INSERT INTO warehouse_stock_ledger(id,source_ledger_id,warehouse_id,product_id,batch_id,txn_id,movement_type,qty_base_milli,value_paise,note,created_at) VALUES(?,?,?,?,?,?,?,?,?,?,?)',
        [
          'legacy:$legacyLedgerId', legacyLedgerId, 'default-main-godown', pid,
          legacyBatchId, legacyTxnId, 'SALE_RETURN', 50000, 26600, null,
          legacyAt.millisecondsSinceEpoch,
        ],
      );

      // The customer buys that legacy return stock again. A subsequent linked
      // return against this new sale must not be counted as another legacy one.
      final laterSaleAt = legacyAt.add(const Duration(seconds: 1));
      final laterSale = await engine.post(PostRequest(
        uuid: newId(),
        type: TxnType.sale,
        customerId: customer,
        at: laterSaleAt,
        lines: [bagLine(pid)],
        payments: const [],
      ));
      final laterSaleLot = await (db.select(db.stockLedger)
            ..where((l) => l.txnId.equals(laterSale.txn.id) & l.movementType.equals('SALE')))
          .getSingle();
      expect(laterSaleLot.batchId, legacyBatchId);

      await engine.post(PostRequest(
        uuid: newId(),
        type: TxnType.saleReturn,
        customerId: customer,
        at: laterSaleAt.add(const Duration(seconds: 1)),
        lines: [bagLine(pid, batchId: laterSaleLot.batchId)],
        payments: const [],
      ));

      final returnable = await ProductRepository(db).getSaleReturnBatches(customer, pid);
      expect(returnable.map((lot) => lot.id), [originalSaleLot.batchId]);
      expect(returnable.single.returnableMilli, 50000);
    });

    test('a customer cannot return more than the quantity sold from the selected lot', () async {
      final pid = await addUrea(db);
      await buyBags(engine, pid, 2);
      final customer = await addCustomer(db, 'Ramesh');
      final sale = await sellBags(pid, 1, customerId: customer, pay: const []);
      final soldMovement = await (db.select(db.stockLedger)
            ..where((l) => l.txnId.equals(sale.txn.id) & l.movementType.equals('SALE')))
          .getSingle();
      await expectLater(
        engine.post(PostRequest(
          uuid: newId(),
          type: TxnType.saleReturn,
          customerId: customer,
          lines: [bagLine(pid, bags: 2, batchId: soldMovement.batchId)],
          payments: const [],
        )),
        throwsA(isA<EngineException>().having((e) => e.code, 'code', 'SALE_RETURN_QTY')),
      );
      expect(await stockOf(db, pid), 50000);
    });

    test('purchase return takes stock out and reduces what we owe the supplier', () async {
      final pid = await addUrea(db);
      final sid = await addSupplier(db);
      await buyBags(engine, pid, 4, supplierId: sid, pay: const []);
      expect(await balanceOf(db, PartyKind.supplier, sid), 4 * 26600);
      final supplierLot = (await ProductRepository(db).getSupplierBatches(sid)).single;
      await engine.post(PostRequest(
        uuid: newId(),
        type: TxnType.purchaseReturn,
        supplierId: sid,
        lines: [bagLine(pid, bags: 1, ratePaise: 26600, batchId: supplierLot.id, batchNo: supplierLot.batchNo)],
        payments: const [],
      ));
      expect(await stockOf(db, pid), 3 * 50000);
      expect(await balanceOf(db, PartyKind.supplier, sid), 3 * 26600);
    });

    test('purchase return consumes the selected supplier original batch only', () async {
      final pid = await addUrea(db);
      final supplierA = await addSupplier(db, 'Supplier A');
      final supplierB = await addSupplier(db, 'Supplier B');
      final purchaseA = await buyBags(engine, pid, 1, supplierId: supplierA, batchNo: 'A-LOT');
      await buyBags(engine, pid, 1, supplierId: supplierB, batchNo: 'B-LOT');
      final originalA = await (db.select(db.stockLedger)
            ..where((l) => l.txnId.equals(purchaseA.txn.id) & l.movementType.equals('PURCHASE')))
          .getSingle();

      await engine.post(PostRequest(
        uuid: newId(),
        type: TxnType.purchaseReturn,
        supplierId: supplierA,
        lines: [bagLine(pid, bags: 1, ratePaise: 26600, batchId: originalA.batchId, batchNo: 'A-LOT')],
        payments: const [],
      ));
      final returned = await (db.select(db.stockLedger)
            ..where((l) => l.movementType.equals('PURCHASE_RETURN')))
          .getSingle();
      expect(returned.batchId, originalA.batchId);
      expect(await ProductRepository(db).getSupplierBatches(supplierA), isEmpty);
      expect((await ProductRepository(db).getSupplierBatches(supplierB)), hasLength(1));
      expect(await stockOf(db, pid), 50000);
    });

    test('purchase return cannot take stock belonging to another supplier', () async {
      final pid = await addUrea(db);
      final supplierA = await addSupplier(db, 'Supplier A');
      final supplierB = await addSupplier(db, 'Supplier B');
      await buyBags(engine, pid, 1, supplierId: supplierA);
      await buyBags(engine, pid, 1, supplierId: supplierB);
      final supplierALot = (await ProductRepository(db).getSupplierBatches(supplierA)).single;
      await expectLater(
        engine.post(PostRequest(
          uuid: newId(),
          type: TxnType.purchaseReturn,
          supplierId: supplierA,
          lines: [bagLine(pid, bags: 2, ratePaise: 26600, batchId: supplierALot.id, batchNo: supplierALot.batchNo)],
          payments: const [],
        )),
        throwsA(isA<EngineException>().having((e) => e.code, 'code', 'SUPPLIER_LOT_STOCK')),
      );
      expect(await stockOf(db, pid), 100000);
    });
  });

  group('integrity', () {
    test('posting the same UUID twice saves it once (duplicate submission)', () async {
      final pid = await addUrea(db);
      await buyBags(engine, pid, 5);
      final id = newId();
      final first = await sellBags(pid, 1, uuid: id);
      final second = await sellBags(pid, 1, uuid: id);
      expect(first.duplicate, isFalse);
      expect(second.duplicate, isTrue);
      expect(second.txn.invoiceNo, first.txn.invoiceNo);
      expect(await stockOf(db, pid), 4 * 50000);
      final n = await (db.select(db.txns)..where((t) => t.type.equals('SALE'))).get();
      expect(n, hasLength(1));
    });

    test('completed transactions, items, ledger and payments cannot be changed or deleted', () async {
      final pid = await addUrea(db);
      await buyBags(engine, pid, 2);
      for (final sql in [
        'UPDATE transactions SET total_paise = 1',
        'DELETE FROM transactions',
        'UPDATE transaction_items SET qty_milli = 1',
        'DELETE FROM transaction_items',
        'UPDATE stock_ledger SET qty_base_milli = 1',
        'DELETE FROM stock_ledger',
        'UPDATE payments SET amount_paise = 1',
        'DELETE FROM payments',
        'DELETE FROM audit_logs',
      ]) {
        await expectLater(db.customStatement(sql), throwsA(anything), reason: sql);
      }
      expect(await stockOf(db, pid), 100000);
    });

    test('every transaction leaves an audit record', () async {
      final pid = await addUrea(db);
      final r = await buyBags(engine, pid, 1);
      final logs = await (db.select(db.auditLogs)
            ..where((a) => a.entity.equals('transaction') & a.entityId.equals(r.txn.id)))
          .get();
      expect(logs, hasLength(1));
    });

    test('database has the expected schema version and indexes', () async {
      final v = await db.customSelect('PRAGMA user_version').getSingle();
      expect(v.read<int>('user_version'), AppDatabase.currentSchema);
      final idx = await db
          .customSelect("SELECT name FROM sqlite_master WHERE type = 'index' AND name LIKE 'idx_%'")
          .get();
      expect(idx.length, greaterThan(10));
    });

    test('large inventory: 3000 products, indexed search stays fast and correct', () async {
      final repo = db;
      final now = DateTime.now();
      await repo.batch((b) {
        b.insertAll(repo.products, [
          for (var i = 0; i < 3000; i++)
            ProductsCompanion.insert(
              id: 'p$i',
              name: 'Product $i',
              createdAt: now,
              updatedAt: now,
              searchText: Value('product $i'),
            )
        ]);
      });
      final sw = Stopwatch()..start();
      final rows = await db.customSelect(
        "SELECT id FROM products WHERE search_text LIKE '%product 2999%' AND is_active = 1",
      ).get();
      sw.stop();
      expect(rows, hasLength(1));
      expect(sw.elapsedMilliseconds, lessThan(500));
    });
  });
}
