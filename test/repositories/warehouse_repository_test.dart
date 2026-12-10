import 'package:flutter_test/flutter_test.dart';
import 'package:nonentity/application/transaction_engine.dart';
import 'package:drift/drift.dart';
import 'package:nonentity/core/utils/ids.dart';
import 'package:nonentity/data/db/app_database.dart';
import 'package:nonentity/data/repositories/warehouse_repository.dart';

import '../support/helpers.dart';

void main() {
  late AppDatabase db;
  late String productId;
  late String supplierId;
  late String shopId;
  late WarehouseRepository repo;

  setUp(() async {
    db = memoryDb();
    productId = await addUrea(db);
    supplierId = await addSupplier(db);
    repo = WarehouseRepository(db);
    shopId = await repo.create(name: 'Shop Store', aliases: 'shop, dukaan');
    await buyBags(TransactionEngine(db), productId, 4,
        supplierId: supplierId, batchNo: 'LOT-ORIGINAL');
  });

  tearDown(() => db.close());

  test('transfer preserves total stock and original supplier batch provenance', () async {
    final all = await repo.list();
    final main = all.singleWhere((w) => w.id == 'default-main-godown');
    final lot = (await repo.batches(main.id, productId: productId))
        .singleWhere((b) => b.batchNo == 'LOT-ORIGINAL');

    const transferId = 'test-transfer-0001';
    Future<void> performTransfer() => repo.transfer(
          uuid: transferId,
          fromWarehouseId: main.id,
          toWarehouseId: shopId,
          batchId: lot.batchId,
          qtyBaseMilli: 50000,
        );

    await performTransfer();
    final mainAfter = await repo.batches(main.id, productId: productId);
    final shopAfter = await repo.batches(shopId, productId: productId);
    expect(mainAfter.single.balanceMilli, 150000);
    expect(shopAfter.single.balanceMilli, 50000);
    expect(shopAfter.single.supplierName, 'Sharma Traders');
    // The active-godown product query must show only Main Godown; the
    // company-wide ledger stays unchanged by a transfer.
    expect(await stockOf(db, productId), 150000);
    final companyTotal = await db.customSelect(
      'SELECT COALESCE(SUM(qty_base_milli),0) AS qty FROM stock_ledger WHERE product_id=?',
      variables: [Variable.withString(productId)],
    ).getSingle();
    expect(companyTotal.read<int>('qty'), 200000);

    // Same operation/UUID is safe to retry and cannot move the stock twice.
    await performTransfer();
    final afterRetry = await db.customSelect(
      'SELECT COALESCE(SUM(qty_base_milli),0) AS qty FROM stock_ledger WHERE product_id=?',
      variables: [Variable.withString(productId)],
    ).getSingle();
    expect(afterRetry.read<int>('qty'), 200000);

    final globalTransfers = await db.customSelect(
      "SELECT movement_type, SUM(qty_base_milli) AS qty FROM stock_ledger WHERE movement_type LIKE 'TRANSFER_%' GROUP BY movement_type ORDER BY movement_type",
    ).get();
    expect(globalTransfers.length, 2);
    expect(globalTransfers.fold<int>(0, (sum, row) => sum + row.read<int>('qty')), 0);
  });

  test('transfer rejects same godown and quantities above source balance', () async {
    final all = await repo.list();
    final main = all.singleWhere((w) => w.id == 'default-main-godown');
    final lot = (await repo.batches(main.id, productId: productId)).single;

    await expectLater(
      repo.transfer(uuid: newId(), fromWarehouseId: main.id,
          toWarehouseId: main.id, batchId: lot.batchId, qtyBaseMilli: 1),
      throwsArgumentError,
    );
    await expectLater(
      repo.transfer(uuid: newId(), fromWarehouseId: main.id,
          toWarehouseId: shopId, batchId: lot.batchId, qtyBaseMilli: 200001),
      throwsA(isA<StateError>()),
    );
  });
}
