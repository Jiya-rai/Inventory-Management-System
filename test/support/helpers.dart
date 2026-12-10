import 'package:drift/native.dart';
import 'package:nonentity/application/transaction_engine.dart';
import 'package:nonentity/core/utils/ids.dart';
import 'package:nonentity/data/db/app_database.dart';
import 'package:nonentity/data/repositories/party_repository.dart';
import 'package:nonentity/data/repositories/product_repository.dart';
import 'package:nonentity/data/repositories/settings_repository.dart';
import 'package:nonentity/domain/enums.dart';
import 'package:nonentity/domain/models.dart';

AppDatabase memoryDb() => AppDatabase(NativeDatabase.memory());

/// Product "Urea": base unit kg, units kg and Bag (= 50 kg, default).
Future<String> addUrea(AppDatabase db, {String name = 'Urea', int lowStockKg = 0}) =>
    ProductRepository(db).save(ProductInput(
      name: name,
      aliases: 'यूरिया, yuriya',
      baseUnit: 'kg',
      lowStockMilli: lowStockKg * 1000,
      units: const [
        UnitOption(name: 'kg', factorMilli: 1000, salePricePaise: 600, costPricePaise: 532),
        UnitOption(name: 'Bag', factorMilli: 50000, salePricePaise: 30000, costPricePaise: 26600, isDefault: true),
      ],
    ));

Future<String> addCustomer(AppDatabase db, [String name = 'Ramesh']) =>
    PartyRepository(db).save(PartyInput(kind: PartyKind.customer, name: name, aliases: 'रमेश'));

Future<String> addSupplier(AppDatabase db, [String name = 'Sharma Traders']) =>
    PartyRepository(db).save(PartyInput(kind: PartyKind.supplier, name: name));

Future<int> stockOf(AppDatabase db, String productId) async =>
    (await ProductRepository(db).getRow(productId))!.stockMilli;

Future<int> balanceOf(AppDatabase db, PartyKind kind, String id) async =>
    (await PartyRepository(db).get(kind, id))!.balancePaise;

LineInput bagLine(String productId, {int bags = 1, int ratePaise = 30000, DateTime? expiry, String? batchNo, String? batchId}) => LineInput(
      productId: productId,
      unitName: 'Bag',
      unitFactorMilli: 50000,
      qtyMilli: bags * 1000,
      ratePaise: ratePaise,
      expiry: expiry,
      batchNo: batchNo,
      batchId: batchId,
    );

LineInput kgLine(String productId, {int kg = 1, int ratePaise = 600}) => LineInput(
      productId: productId,
      unitName: 'kg',
      unitFactorMilli: 1000,
      qtyMilli: kg * 1000,
      ratePaise: ratePaise,
    );

/// Receives [bags] bags at ₹266 per bag.
Future<PostResult> buyBags(TransactionEngine e, String productId, int bags,
    {String? supplierId, DateTime? expiry, String? batchNo, int ratePaise = 26600, List<PaymentInput>? pay}) {
  final total = bags * ratePaise;
  return e.post(PostRequest(
    uuid: newId(),
    type: TxnType.purchase,
    supplierId: supplierId,
    lines: [bagLine(productId, bags: bags, ratePaise: ratePaise, expiry: expiry, batchNo: batchNo)],
    payments: pay ?? [PaymentInput(PayMode.cash, total)],
  ));
}

Future<void> setSetting(AppDatabase db, String key, String value) =>
    SettingsRepository(db).set(key, value);
