import 'dart:io';

import 'package:drift/drift.dart';
import 'package:drift/native.dart';
import 'package:path/path.dart' as p;
import 'package:path_provider/path_provider.dart';

import 'tables.dart';

part 'app_database.g.dart';

@DriftDatabase(tables: [
  Categories,
  Products,
  ProductUnits,
  Customers,
  Suppliers,
  Batches,
  Txns,
  TxnItems,
  StockLedger,
  Payments,
  SettingRows,
  AuditLogs,
])
class AppDatabase extends _$AppDatabase {
  AppDatabase(super.e);

  /// Bump when tables change and add a step in [onUpgrade].
  static const int currentSchema = 3;

  @override
  int get schemaVersion => currentSchema;

  @override
  MigrationStrategy get migration => MigrationStrategy(
        onCreate: (m) async {
          await m.createAll();
          await _installExtras();
        },
        onUpgrade: (m, from, to) async {
          // v2 adds product_media. It is created idempotently for both fresh and
          // upgraded databases, so existing inventory data is preserved.
          if (from < 2) {
            await customStatement(
              'CREATE TABLE IF NOT EXISTS product_media ('
              'product_id TEXT PRIMARY KEY NOT NULL REFERENCES products(id) ON DELETE CASCADE, '
              "image_data BLOB NOT NULL, mime_type TEXT NOT NULL DEFAULT 'image/jpeg', "
              'updated_at INTEGER NOT NULL)'
            );
          }
          await _installExtras();
        },
        beforeOpen: (details) async {
          await customStatement('PRAGMA foreign_keys = ON');
        },
      );

  /// Indexes + immutability triggers (all idempotent).
  Future<void> _installExtras() async {
    // New tables are installed before their indexes. All statements are
    // idempotent so a partially completed prior install can safely recover.
    const schema = <String>[
      "CREATE TABLE IF NOT EXISTS warehouses (id TEXT PRIMARY KEY NOT NULL, name TEXT NOT NULL COLLATE NOCASE UNIQUE, aliases TEXT NOT NULL DEFAULT '', address TEXT, is_default INTEGER NOT NULL DEFAULT 0 CHECK(is_default IN (0,1)), is_active INTEGER NOT NULL DEFAULT 1 CHECK(is_active IN (0,1)), created_at INTEGER NOT NULL)",
      "CREATE TABLE IF NOT EXISTS txn_warehouse (txn_id TEXT PRIMARY KEY NOT NULL REFERENCES transactions(id), warehouse_id TEXT NOT NULL REFERENCES warehouses(id))",
      "CREATE TABLE IF NOT EXISTS warehouse_stock_ledger (id TEXT PRIMARY KEY NOT NULL, source_ledger_id TEXT UNIQUE, warehouse_id TEXT NOT NULL REFERENCES warehouses(id), product_id TEXT NOT NULL REFERENCES products(id), batch_id TEXT REFERENCES batches(id), txn_id TEXT REFERENCES transactions(id), txn_item_id TEXT, transfer_id TEXT, transfer_line_id TEXT, movement_type TEXT NOT NULL, qty_base_milli INTEGER NOT NULL, value_paise INTEGER NOT NULL DEFAULT 0, note TEXT, created_at INTEGER NOT NULL)",
      "CREATE TABLE IF NOT EXISTS warehouse_transfers (id TEXT PRIMARY KEY NOT NULL, from_warehouse_id TEXT NOT NULL REFERENCES warehouses(id), to_warehouse_id TEXT NOT NULL REFERENCES warehouses(id), note TEXT, created_at INTEGER NOT NULL)",
      "CREATE TABLE IF NOT EXISTS warehouse_transfer_lines (id TEXT PRIMARY KEY NOT NULL, transfer_id TEXT NOT NULL REFERENCES warehouse_transfers(id), product_id TEXT NOT NULL REFERENCES products(id), batch_id TEXT NOT NULL REFERENCES batches(id), qty_base_milli INTEGER NOT NULL CHECK(qty_base_milli > 0), unit_cost_paise INTEGER NOT NULL DEFAULT 0)",
      "CREATE TABLE IF NOT EXISTS expenses (id TEXT PRIMARY KEY NOT NULL, category TEXT NOT NULL, amount_paise INTEGER NOT NULL CHECK(amount_paise > 0), mode TEXT NOT NULL DEFAULT 'CASH', note TEXT, created_at INTEGER NOT NULL)",
    ];
    for (final statement in schema) {
      await customStatement(statement);
    }

    final now = DateTime.now().millisecondsSinceEpoch;
    await customStatement(
      "INSERT OR IGNORE INTO warehouses(id,name,aliases,is_default,is_active,created_at) VALUES('default-main-godown','Main Godown','main,main godown,godown,warehouse',1,1,?)",
      [now],
    );
    await customStatement(
      "INSERT OR IGNORE INTO settings(setting_key,setting_value) VALUES('active_warehouse_id','default-main-godown')",
    );
    await customStatement(
      "UPDATE settings SET setting_value='default-main-godown' WHERE setting_key='active_warehouse_id' AND NOT EXISTS(SELECT 1 FROM warehouses WHERE id=settings.setting_value AND is_active=1)",
    );
    // Backfill every historical stock movement into the default godown exactly
    // once. source_ledger_id is unique, making this migration repeat-safe.
    await customStatement(
      "INSERT OR IGNORE INTO warehouse_stock_ledger(id,source_ledger_id,warehouse_id,product_id,batch_id,txn_id,txn_item_id,movement_type,qty_base_milli,value_paise,note,created_at) SELECT 'legacy:'||l.id,l.id,'default-main-godown',l.product_id,l.batch_id,l.txn_id,l.txn_item_id,l.movement_type,l.qty_base_milli,l.value_paise,l.note,l.created_at FROM stock_ledger l",
    );
    await customStatement(
      "INSERT OR IGNORE INTO txn_warehouse(txn_id,warehouse_id) SELECT DISTINCT txn_id,'default-main-godown' FROM stock_ledger WHERE txn_id IS NOT NULL",
    );

    const statements = <String>[
      // ---- product photos live in SQLite so encrypted backups/restores include them
      "CREATE TABLE IF NOT EXISTS product_media (product_id TEXT PRIMARY KEY NOT NULL REFERENCES products(id) ON DELETE CASCADE, image_data BLOB NOT NULL, mime_type TEXT NOT NULL DEFAULT 'image/jpeg', updated_at INTEGER NOT NULL)",
      // ---- indexes
      'CREATE INDEX IF NOT EXISTS idx_products_search ON products(search_text)',
      'CREATE INDEX IF NOT EXISTS idx_products_name ON products(name COLLATE NOCASE)',
      "CREATE UNIQUE INDEX IF NOT EXISTS idx_products_barcode ON products(barcode) WHERE barcode IS NOT NULL AND barcode != ''",
      'CREATE INDEX IF NOT EXISTS idx_units_product ON product_units(product_id)',
      'CREATE INDEX IF NOT EXISTS idx_units_barcode ON product_units(barcode)',
      'CREATE INDEX IF NOT EXISTS idx_batches_product ON batches(product_id)',
      'CREATE INDEX IF NOT EXISTS idx_ledger_product ON stock_ledger(product_id)',
      'CREATE INDEX IF NOT EXISTS idx_ledger_batch ON stock_ledger(batch_id)',
      'CREATE INDEX IF NOT EXISTS idx_ledger_txn ON stock_ledger(txn_id)',
      'CREATE INDEX IF NOT EXISTS idx_ledger_created ON stock_ledger(created_at)',
      'CREATE INDEX IF NOT EXISTS idx_txn_created ON transactions(created_at)',
      'CREATE INDEX IF NOT EXISTS idx_txn_type_created ON transactions(type, created_at)',
      'CREATE INDEX IF NOT EXISTS idx_txn_customer ON transactions(customer_id)',
      'CREATE INDEX IF NOT EXISTS idx_txn_supplier ON transactions(supplier_id)',
      'CREATE INDEX IF NOT EXISTS idx_items_txn ON transaction_items(txn_id)',
      'CREATE INDEX IF NOT EXISTS idx_items_product ON transaction_items(product_id)',
      'CREATE INDEX IF NOT EXISTS idx_pay_customer ON payments(customer_id)',
      'CREATE INDEX IF NOT EXISTS idx_pay_supplier ON payments(supplier_id)',
      'CREATE INDEX IF NOT EXISTS idx_pay_created ON payments(created_at)',
      'CREATE INDEX IF NOT EXISTS idx_audit_entity ON audit_logs(entity, entity_id)',
      'CREATE UNIQUE INDEX IF NOT EXISTS idx_warehouses_default ON warehouses(is_default) WHERE is_default = 1',
      'CREATE INDEX IF NOT EXISTS idx_wsl_warehouse_product ON warehouse_stock_ledger(warehouse_id, product_id)',
      'CREATE INDEX IF NOT EXISTS idx_wsl_batch_warehouse ON warehouse_stock_ledger(batch_id, warehouse_id)',
      'CREATE INDEX IF NOT EXISTS idx_wsl_txn ON warehouse_stock_ledger(txn_id)',
      'CREATE INDEX IF NOT EXISTS idx_transfer_from ON warehouse_transfers(from_warehouse_id, created_at)',
      'CREATE INDEX IF NOT EXISTS idx_transfer_to ON warehouse_transfers(to_warehouse_id, created_at)',
      'CREATE INDEX IF NOT EXISTS idx_transfer_lines_transfer ON warehouse_transfer_lines(transfer_id)',
      'CREATE INDEX IF NOT EXISTS idx_expenses_created ON expenses(created_at)',
      'CREATE INDEX IF NOT EXISTS idx_expenses_category ON expenses(category, created_at)',
    ];
    for (final s in statements) {
      await customStatement(s);
    }
    // ---- immutability: completed transactions, their items, the stock ledger,
    // payments and the audit trail can be inserted but never changed or deleted.
    const immutable = <String>[
      'transactions',
      'transaction_items',
      'stock_ledger',
      'payments',
      'audit_logs',
      'warehouse_stock_ledger',
      'warehouse_transfers',
      'warehouse_transfer_lines',
      'expenses',
    ];
    for (final t in immutable) {
      await customStatement(
          "CREATE TRIGGER IF NOT EXISTS trg_${t}_no_update BEFORE UPDATE ON $t "
          "BEGIN SELECT RAISE(ABORT, 'IMMUTABLE_RECORD'); END");
      await customStatement(
          "CREATE TRIGGER IF NOT EXISTS trg_${t}_no_delete BEFORE DELETE ON $t "
          "BEGIN SELECT RAISE(ABORT, 'IMMUTABLE_RECORD'); END");
    }
  }
}

/// File name of the live database inside the app documents directory.
const String kDbFileName = 'nonentity.sqlite';

Future<File> databaseFile() async {
  final dir = await getApplicationDocumentsDirectory();
  return File(p.join(dir.path, kDbFileName));
}

Future<QueryExecutor> openAppConnection() async {
  final file = await databaseFile();
  return NativeDatabase.createInBackground(file);
}
