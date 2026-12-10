# Hotfix notes — 25 Nov 2026

This patch addresses the compile/analyzer failures reported in the supplied Windows PowerShell log.

## Source fixes

- Removed `const` from Drift `Variable.withString(fallback)` use; the resolved Drift API does not expose that as a const constructor.
- Corrected four `_insertStockMovement` calls to use its required `at:` parameter (the lower-level `StockLedgerCompanion.insert` still correctly uses `createdAt:`).
- Added the central `warehouseRepositoryProvider` import to transaction entry.
- Made FutureBuilder error rendering null-safe in expenses, godowns and stock-transfer screens.
- Added mounted checks around asynchronous confirmation flows.
- Added `image` as a direct dependency because product editing imports `package:image`.
- Removed an unnecessary typed-data import and added explicit braces to an if-return block.

## Test fixes

- Added the Drift import required for Drift expression operators in the report test.
- Hid Drift's `isNotNull` symbol in a test that intends to use the matcher named `isNotNull`.
- Updated supplier purchase history tests to match the existing public shape: `history.summary.invoiceCount` and `history.summary.products`.

## Setup fix

- Removed the obsolete `--delete-conflicting-outputs` argument from setup scripts and setup documentation because the resolved build_runner CLI reports it as removed/ignored.

## Verification performed here

- `python tool/verify_inventory_schema.py`: PASS (migration DDL/indexes, idempotent legacy-stock backfill, transfer balance, supplier provenance, expense ledger, immutable records and foreign keys).
- Static source assertions for each reported compile issue: PASS.
- Flutter analyze, Flutter tests and Android release build: NOT RUN here because this environment does not have Flutter/Dart/Android SDK. They must be run on the Windows development machine.
