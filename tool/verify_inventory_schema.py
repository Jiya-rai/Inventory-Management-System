#!/usr/bin/env python3
"""SQLite smoke-test for the exact extra-table/index SQL in app_database.dart.

Uses only the Python standard library. It creates the same core table names and
columns used by Drift, applies the source's extras lists, backfills legacy stock,
and checks transfer, provenance, idempotency, and immutable-record invariants.
This is not a replacement for Flutter/Drift integration tests.
"""
from __future__ import annotations

import ast
import re
import sqlite3
from pathlib import Path

ROOT = Path(__file__).resolve().parents[1]
DB_SOURCE = (ROOT / "lib/data/db/app_database.dart").read_text(encoding="utf-8")


def dart_string_list(marker: str) -> list[str]:
    marker_at = DB_SOURCE.index(marker)
    open_at = DB_SOURCE.index("[", marker_at)
    depth = 0
    quote = None
    escaped = False
    end_at = None
    for i in range(open_at, len(DB_SOURCE)):
        ch = DB_SOURCE[i]
        if quote:
            if escaped:
                escaped = False
            elif ch == "\\":
                escaped = True
            elif ch == quote:
                quote = None
            continue
        if ch in ("'", '"'):
            quote = ch
        elif ch == "[":
            depth += 1
        elif ch == "]":
            depth -= 1
            if depth == 0:
                end_at = i
                break
    if end_at is None:
        raise AssertionError(f"Could not find end of Dart list: {marker}")

    body = DB_SOURCE[open_at + 1:end_at]
    values: list[str] = []
    literal_re = re.compile(r'''^\s*("(?:\\.|[^"\\])*"|'(?:\\.|[^'\\])*')\s*,?\s*$''')
    for line in body.splitlines():
        match = literal_re.match(line)
        if match:
            value = ast.literal_eval(match.group(1))
            if isinstance(value, str):
                values.append(value)
    return values


schema_sql = dart_string_list("const schema = <String>")
index_sql = dart_string_list("const statements = <String>")
assert len(schema_sql) == 6, f"Expected 6 schema DDL statements, got {len(schema_sql)}"
assert len(index_sql) >= 25, f"Index DDL extraction incomplete: {len(index_sql)}"

con = sqlite3.connect(":memory:")
con.execute("PRAGMA foreign_keys=ON")
con.executescript("""
CREATE TABLE categories(id TEXT PRIMARY KEY, name TEXT UNIQUE NOT NULL, created_at INTEGER NOT NULL);
CREATE TABLE products(id TEXT PRIMARY KEY, name TEXT NOT NULL, aliases TEXT NOT NULL DEFAULT '', barcode TEXT, category_id TEXT, base_unit TEXT NOT NULL DEFAULT 'kg', gst_bps INTEGER NOT NULL DEFAULT 0, low_stock_milli INTEGER NOT NULL DEFAULT 0, is_active INTEGER NOT NULL DEFAULT 1, search_text TEXT NOT NULL DEFAULT '', created_at INTEGER NOT NULL, updated_at INTEGER NOT NULL);
CREATE TABLE product_units(id TEXT PRIMARY KEY, product_id TEXT NOT NULL, name TEXT NOT NULL, factor_milli INTEGER NOT NULL, sale_price_paise INTEGER NOT NULL DEFAULT 0, cost_price_paise INTEGER NOT NULL DEFAULT 0, barcode TEXT, is_default INTEGER NOT NULL DEFAULT 0, sort_order INTEGER NOT NULL DEFAULT 0);
CREATE TABLE customers(id TEXT PRIMARY KEY, name TEXT NOT NULL, phone TEXT, address TEXT, gstin TEXT, aliases TEXT NOT NULL DEFAULT '', is_active INTEGER NOT NULL DEFAULT 1, created_at INTEGER NOT NULL);
CREATE TABLE suppliers(id TEXT PRIMARY KEY, name TEXT NOT NULL, phone TEXT, address TEXT, gstin TEXT, aliases TEXT NOT NULL DEFAULT '', is_active INTEGER NOT NULL DEFAULT 1, created_at INTEGER NOT NULL);
CREATE TABLE batches(id TEXT PRIMARY KEY, product_id TEXT NOT NULL, batch_no TEXT NOT NULL, expiry_date INTEGER, received_at INTEGER NOT NULL, qty_received_milli INTEGER NOT NULL, cost_total_paise INTEGER NOT NULL, source TEXT NOT NULL DEFAULT '');
CREATE TABLE transactions(id TEXT PRIMARY KEY, invoice_no TEXT UNIQUE NOT NULL, type TEXT NOT NULL, customer_id TEXT, supplier_id TEXT, subtotal_paise INTEGER NOT NULL, discount_paise INTEGER NOT NULL DEFAULT 0, tax_paise INTEGER NOT NULL DEFAULT 0, total_paise INTEGER NOT NULL, prices_include_gst INTEGER NOT NULL DEFAULT 0, note TEXT, source TEXT NOT NULL DEFAULT 'MANUAL', voice_transcript TEXT, created_at INTEGER NOT NULL);
CREATE TABLE transaction_items(id TEXT PRIMARY KEY, txn_id TEXT NOT NULL, product_id TEXT NOT NULL, product_name TEXT NOT NULL, unit_name TEXT NOT NULL, unit_factor_milli INTEGER NOT NULL, qty_milli INTEGER NOT NULL, rate_paise INTEGER NOT NULL, gross_paise INTEGER NOT NULL, discount_paise INTEGER NOT NULL DEFAULT 0, tax_paise INTEGER NOT NULL DEFAULT 0, gst_bps INTEGER NOT NULL DEFAULT 0, batch_no TEXT);
CREATE TABLE stock_ledger(id TEXT PRIMARY KEY, product_id TEXT NOT NULL, batch_id TEXT, txn_id TEXT, txn_item_id TEXT, movement_type TEXT NOT NULL, qty_base_milli INTEGER NOT NULL, value_paise INTEGER NOT NULL DEFAULT 0, note TEXT, created_at INTEGER NOT NULL);
CREATE TABLE payments(id TEXT PRIMARY KEY, txn_id TEXT, customer_id TEXT, supplier_id TEXT, direction TEXT NOT NULL, mode TEXT NOT NULL, amount_paise INTEGER NOT NULL, note TEXT, created_at INTEGER NOT NULL);
CREATE TABLE settings(setting_key TEXT PRIMARY KEY, setting_value TEXT NOT NULL);
CREATE TABLE audit_logs(id TEXT PRIMARY KEY, entity TEXT NOT NULL, entity_id TEXT NOT NULL, action TEXT NOT NULL, detail TEXT NOT NULL DEFAULT '', created_at INTEGER NOT NULL);
""")

# A representative legacy purchase and its original supplier lot.
con.execute("INSERT INTO products(id,name,base_unit,created_at,updated_at) VALUES('p1','Urea','kg',1,1)")
con.execute("INSERT INTO suppliers(id,name,created_at) VALUES('s1','Sharma Traders',1)")
con.execute("INSERT INTO transactions(id,invoice_no,type,supplier_id,subtotal_paise,total_paise,created_at) VALUES('t1','PUR-1','PURCHASE','s1',106400,106400,1)")
con.execute("INSERT INTO batches(id,product_id,batch_no,received_at,qty_received_milli,cost_total_paise,source) VALUES('b1','p1','LOT-1',1,200000,106400,'PURCHASE')")
con.execute("INSERT INTO stock_ledger(id,product_id,batch_id,txn_id,movement_type,qty_base_milli,value_paise,created_at) VALUES('l1','p1','b1','t1','PURCHASE',200000,106400,1)")

for sql in schema_sql:
    con.execute(sql)
con.execute("INSERT OR IGNORE INTO warehouses(id,name,aliases,is_default,is_active,created_at) VALUES('default-main-godown','Main Godown','main,main godown,godown,warehouse',1,1,2)")
con.execute("INSERT OR IGNORE INTO settings(setting_key,setting_value) VALUES('active_warehouse_id','default-main-godown')")
con.execute("UPDATE settings SET setting_value='default-main-godown' WHERE setting_key='active_warehouse_id' AND NOT EXISTS(SELECT 1 FROM warehouses WHERE id=settings.setting_value AND is_active=1)")
backfill = "INSERT OR IGNORE INTO warehouse_stock_ledger(id,source_ledger_id,warehouse_id,product_id,batch_id,txn_id,txn_item_id,movement_type,qty_base_milli,value_paise,note,created_at) SELECT 'legacy:'||l.id,l.id,'default-main-godown',l.product_id,l.batch_id,l.txn_id,l.txn_item_id,l.movement_type,l.qty_base_milli,l.value_paise,l.note,l.created_at FROM stock_ledger l"
con.execute(backfill)
con.execute("INSERT OR IGNORE INTO txn_warehouse(txn_id,warehouse_id) SELECT DISTINCT txn_id,'default-main-godown' FROM stock_ledger WHERE txn_id IS NOT NULL")
for sql in index_sql:
    con.execute(sql)

for table in ['transactions', 'transaction_items', 'stock_ledger', 'payments', 'audit_logs', 'warehouse_stock_ledger', 'warehouse_transfers', 'warehouse_transfer_lines', 'expenses']:
    con.execute(f"CREATE TRIGGER IF NOT EXISTS trg_{table}_no_update BEFORE UPDATE ON {table} BEGIN SELECT RAISE(ABORT, 'IMMUTABLE_RECORD'); END")
    con.execute(f"CREATE TRIGGER IF NOT EXISTS trg_{table}_no_delete BEFORE DELETE ON {table} BEGIN SELECT RAISE(ABORT, 'IMMUTABLE_RECORD'); END")

# Backfill is repeat-safe.
con.execute(backfill)
assert con.execute("SELECT COUNT(*) FROM warehouse_stock_ledger WHERE source_ledger_id='l1'").fetchone()[0] == 1
assert con.execute("SELECT SUM(qty_base_milli) FROM warehouse_stock_ledger WHERE warehouse_id='default-main-godown'").fetchone()[0] == 200000

# Simulate the repository transfer using the same two ledgers, preserving batch source.
con.execute("INSERT INTO warehouses(id,name,aliases,is_default,is_active,created_at) VALUES('shop','Shop Store','shop,dukaan',0,1,3)")
con.execute("INSERT INTO warehouse_transfers(id,from_warehouse_id,to_warehouse_id,note,created_at) VALUES('tr1','default-main-godown','shop','test',4)")
con.execute("INSERT INTO warehouse_transfer_lines(id,transfer_id,product_id,batch_id,qty_base_milli,unit_cost_paise) VALUES('tl1','tr1','p1','b1',50000,532)")
con.execute("INSERT INTO stock_ledger(id,product_id,batch_id,movement_type,qty_base_milli,value_paise,note,created_at) VALUES('out1','p1','b1','TRANSFER_OUT',-50000,-26600,'Transfer to Shop Store',4)")
con.execute("INSERT INTO stock_ledger(id,product_id,batch_id,movement_type,qty_base_milli,value_paise,note,created_at) VALUES('in1','p1','b1','TRANSFER_IN',50000,26600,'Transfer from Main Godown',4)")
con.execute("INSERT INTO warehouse_stock_ledger(id,warehouse_id,product_id,batch_id,transfer_id,transfer_line_id,movement_type,qty_base_milli,value_paise,note,created_at) VALUES('out1','default-main-godown','p1','b1','tr1','tl1','TRANSFER_OUT',-50000,-26600,'Transfer to Shop Store',4)")
con.execute("INSERT INTO warehouse_stock_ledger(id,warehouse_id,product_id,batch_id,transfer_id,transfer_line_id,movement_type,qty_base_milli,value_paise,note,created_at) VALUES('in1','shop','p1','b1','tr1','tl1','TRANSFER_IN',50000,26600,'Transfer from Main Godown',4)")

main_qty = con.execute("SELECT SUM(qty_base_milli) FROM warehouse_stock_ledger WHERE warehouse_id='default-main-godown' AND batch_id='b1'").fetchone()[0]
shop_qty = con.execute("SELECT SUM(qty_base_milli) FROM warehouse_stock_ledger WHERE warehouse_id='shop' AND batch_id='b1'").fetchone()[0]
company_qty = con.execute("SELECT SUM(qty_base_milli) FROM stock_ledger WHERE product_id='p1'").fetchone()[0]
source_supplier = con.execute("SELECT s.name FROM stock_ledger l JOIN transactions t ON t.id=l.txn_id JOIN suppliers s ON s.id=t.supplier_id WHERE l.batch_id='b1' AND t.type='PURCHASE' ORDER BY l.created_at LIMIT 1").fetchone()[0]
assert (main_qty, shop_qty, company_qty, source_supplier) == (150000, 50000, 200000, 'Sharma Traders')

# Expenses table and report arithmetic.
con.execute("INSERT INTO expenses(id,category,amount_paise,mode,note,created_at) VALUES('e1','Rent',10000,'CASH','test',5)")
expense_total = con.execute("SELECT COALESCE(SUM(amount_paise),0) FROM expenses WHERE created_at>=0 AND created_at<10").fetchone()[0]
assert expense_total == 10000

try:
    con.execute("UPDATE expenses SET amount_paise=2 WHERE id='e1'")
except sqlite3.IntegrityError as exc:
    assert 'IMMUTABLE_RECORD' in str(exc)
else:
    raise AssertionError('Expense immutability trigger did not fire')

fk_issues = con.execute('PRAGMA foreign_key_check').fetchall()
assert not fk_issues, fk_issues
print('PASS: extracted migration DDL/indexes, legacy stock backfill idempotency, stock transfer balance, supplier provenance, expense ledger, immutable records, foreign keys')
