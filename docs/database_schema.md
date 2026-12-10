# Database schema (Drift + SQLite, schema version 3)

All primary keys are UUID v4 text. Foreign keys are ON. Money = paise (INTEGER). Quantity = milli-units (INTEGER).
Timestamps = Drift DateTime (unix seconds).

| Table | Purpose | Important columns |
|---|---|---|
| `categories` | product groups | name (unique) |
| `products` | master data | name, aliases (voice names, comma separated), barcode, category_id, base_unit, gst_bps, low_stock_milli, is_active, search_text |
| `product_units` | units per product | name, factor_milli (base units in one unit; base unit = 1000), sale_price_paise, cost_price_paise, barcode, is_default. Unique (product_id, name) |
| `customers` / `suppliers` | parties | name, phone, address, gstin, aliases, is_active |
| `batches` | stock lots | product_id, batch_no, expiry_date, received_at, qty_received_milli, cost_total_paise, source |
| `transactions` | every bill / entry | invoice_no (unique), type, customer_id, supplier_id, subtotal/discount/tax/total_paise, prices_include_gst, source (MANUAL/VOICE), voice_transcript |
| `transaction_items` | lines | snapshots of product name/unit/rate, qty_milli, gross/discount/tax_paise, gst_bps, batch_no |
| `stock_ledger` | **the only record of stock** | product_id, batch_id, txn_id, movement_type, qty_base_milli (signed), value_paise (signed cost) |
| `payments` | money in/out | direction IN/OUT, mode, amount_paise, txn_id (optional), customer_id / supplier_id |
| `settings` | key/value | shop details, GST flags, language, invoice counters (`seq_<prefix>_<FY>`) |
| `audit_logs` | history | entity, entity_id, action, detail JSON |
| `warehouses` | stock locations | name, aliases, address, is_default, is_active |
| `txn_warehouse` | transaction location | txn_id, warehouse_id |
| `warehouse_stock_ledger` | location-wise stock movement mirror | warehouse_id, source_ledger_id, product_id, batch_id, transfer_id, signed qty/value |
| `warehouse_transfers` | transfer header | from_warehouse_id, to_warehouse_id, note, created_at |
| `warehouse_transfer_lines` | original lot moved | transfer_id, product_id, batch_id, qty_base_milli, unit_cost_paise |
| `expenses` | operating expense ledger | category, amount_paise, mode, note, created_at |

## Indexes
products(search_text), products(name NOCASE), unique partial index on products(barcode), product_units(product_id, barcode),
batches(product_id), stock_ledger(product_id, batch_id, txn_id, created_at), transactions(created_at, type+created_at, customer_id, supplier_id),
transaction_items(txn_id, product_id), payments(customer_id, supplier_id, created_at), audit_logs(entity, entity_id).

## Immutability (database triggers)
`transactions`, `transaction_items`, `stock_ledger`, `payments`, `audit_logs`, `warehouse_stock_ledger`, `warehouse_transfers`, `warehouse_transfer_lines`, `expenses`: `BEFORE UPDATE` and `BEFORE DELETE` triggers raise `IMMUTABLE_RECORD`.
Corrections are new entries (returns, adjustments). Products with history are hidden (`is_active = 0`), never deleted.

## Derived values (never stored)
- Company product stock = `SUM(qty_base_milli)` over `stock_ledger`. Active-godown stock = `SUM(qty_base_milli)` over `warehouse_stock_ledger` for that warehouse. Batch balance is grouped by `batch_id` at the relevant scope.
- Customer balance = sales - sale returns - payments IN + payments OUT (amount the customer owes).
- Supplier balance = purchases - purchase returns - payments OUT + payments IN (amount we owe).
- COGS = `-SUM(value_paise)` of SALE and SALE_RETURN ledger rows.

## Migrations
`AppDatabase.currentSchema` is 1. Add a step in `onUpgrade` when it changes. Restore refuses backups made by a newer schema.
