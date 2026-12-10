import 'package:drift/drift.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:nonentity/application/transaction_engine.dart';
import 'package:nonentity/core/utils/dates.dart';
import 'package:nonentity/core/utils/ids.dart';
import 'package:nonentity/data/repositories/report_repository.dart';
import 'package:nonentity/data/repositories/product_repository.dart';
import 'package:nonentity/domain/enums.dart';
import 'package:nonentity/domain/models.dart';

import '../support/helpers.dart';

void main() {
  test('sales and purchase payment modes are net of their own returns only', () async {
    final db = memoryDb();
    try {
      final productId = await addUrea(db);
      final customerId = await addCustomer(db);
      final supplierId = await addSupplier(db);
      final engine = TransactionEngine(db);
      final now = DateTime.now();

      await buyBags(engine, productId, 4, supplierId: supplierId);

      // Sales: receive ₹300 by cash, refund ₹50 by cash on the sale return.
      final sale = await engine.post(PostRequest(
        uuid: newId(),
        type: TxnType.sale,
        customerId: customerId,
        at: now,
        lines: [bagLine(productId, bags: 1, ratePaise: 30000)],
        payments: const [PaymentInput(PayMode.cash, 30000)],
      ));
      final originalSaleLot = await (db.select(db.stockLedger)
            ..where((l) => l.txnId.equals(sale.txn.id) & l.movementType.equals('SALE')))
          .getSingle();
      await engine.post(PostRequest(
        uuid: newId(),
        type: TxnType.saleReturn,
        customerId: customerId,
        at: now,
        lines: [bagLine(productId, bags: 1, ratePaise: 30000, batchId: originalSaleLot.batchId)],
        payments: const [PaymentInput(PayMode.cash, 5000)],
      ));

      // Purchases: pay ₹1,064 by cash, then receive ₹100 on purchase return.
      final supplierLot = (await ProductRepository(db).getSupplierBatches(supplierId)).single;
      await engine.post(PostRequest(
        uuid: newId(),
        type: TxnType.purchaseReturn,
        supplierId: supplierId,
        at: now,
        lines: [bagLine(productId, bags: 1, ratePaise: 26600, batchId: supplierLot.id, batchNo: supplierLot.batchNo)],
        payments: const [PaymentInput(PayMode.cash, 10000)],
      ));

      // Old udhaar receipts must not inflate invoice-level sales collections.
      await engine.postPayment(
        uuid: newId(),
        kind: PartyKind.customer,
        partyId: customerId,
        mode: PayMode.cash,
        amountPaise: 20000,
        at: now,
      );
      // The home dashboard groups every non-cash collection under Digital.
      for (final entry in const [
        (PayMode.upi, 3000),
        (PayMode.bank, 5000),
        (PayMode.card, 2000),
      ]) {
        await engine.postPayment(
          uuid: newId(),
          kind: PartyKind.customer,
          partyId: customerId,
          mode: entry.$1,
          amountPaise: entry.$2,
          at: now,
        );
      }

      final start = DateTime(now.year, now.month, now.day);
      final range = DateRange(start, start.add(const Duration(days: 1)));
      final repo = ReportRepository(db);
      final sales = await repo.trade(sales: true, range: range);
      final purchases = await repo.trade(sales: false, range: range);

      expect(sales.byMode['CASH'], 25000); // ₹300 sale less ₹50 refund
      expect(purchases.byMode['CASH'], 96400); // ₹1,064 purchase less ₹100 return
      expect(sales.net, 0); // one ₹300 sale and one ₹300 return
      expect(sales.daily, hasLength(1));
      expect(sales.daily.single.day, Fmt.isoDay(now));
      expect(sales.daily.single.amountPaise, 0); // daily chart is net of the return

      // The dashboard uses the same typed-date aggregation path as reports.
      final dashboard = await repo.loadDashboard();
      expect(dashboard.digitalToday, 10000); // UPI + bank + card collections
      expect(dashboard.dailySales, hasLength(1));
      expect(dashboard.dailySales.single.day, Fmt.isoDay(now));
      expect(dashboard.dailySales.single.amountPaise, 0);
    } finally {
      await db.close();
    }
  });
}
