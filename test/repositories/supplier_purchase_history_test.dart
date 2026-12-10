import 'package:flutter_test/flutter_test.dart';
import 'package:nonentity/application/transaction_engine.dart';
import 'package:nonentity/data/db/app_database.dart';
import 'package:nonentity/data/repositories/product_repository.dart';
import 'package:nonentity/domain/enums.dart';
import 'package:nonentity/core/utils/ids.dart';

import '../support/helpers.dart';

void main() {
  late AppDatabase db;
  late TransactionEngine engine;
  late ProductRepository products;

  setUp(() {
    db = memoryDb();
    engine = TransactionEngine(db);
    products = ProductRepository(db);
  });

  tearDown(() => db.close());

  test('supplier purchase history reports purchased, returned and net quantities per product', () async {
    final productId = await addUrea(db);
    final supplierId = await addSupplier(db, 'Sharma Traders');
    await engine.post(PostRequest(
      uuid: newId(),
      type: TxnType.purchase,
      supplierId: supplierId,
      lines: [
        LineInput(
          productId: productId,
          unitName: 'Bag',
          unitFactorMilli: 50000,
          qtyMilli: 2000,
          ratePaise: 26600,
        ),
      ],
    ));

    final purchaseBatch = await (db.select(db.batches)
          ..where((b) => b.productId.equals(productId)))
        .getSingle();
    await engine.post(PostRequest(
      uuid: newId(),
      type: TxnType.purchaseReturn,
      supplierId: supplierId,
      lines: [
        LineInput(
          productId: productId,
          unitName: 'Bag',
          unitFactorMilli: 50000,
          qtyMilli: 1000,
          ratePaise: 26600,
          batchId: purchaseBatch.id,
        ),
      ],
    ));

    final history = await products.getSupplierPurchaseHistory(supplierId);
    expect(history.summary.invoiceCount, 1);
    expect(history.summary.products, hasLength(1));
    expect(history.summary.products.single.purchasedMilli, 100000);
    expect(history.summary.products.single.returnedMilli, 50000);
    expect(history.summary.products.single.netPurchasedMilli, 50000);
    expect(history.summary.products.single.purchasedValuePaise, greaterThan(0));
    expect(history.summary.products.single.returnedValuePaise, greaterThan(0));
  });
}
