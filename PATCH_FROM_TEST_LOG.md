# Hotfix from Windows test output — 25 Nov 2026

The supplied run reports `flutter analyze` clean, but `flutter test` ends with 120 passing and 4 failing tests. This patch addresses the four reported failures.

## Fixes

1. **Product photo SQLite binding** — `customStatement` now receives primitive values (`String`, `Uint8List`, `int`) rather than Drift `Variable` wrappers. `customSelect` continues to use `Variable` objects as required.
2. **Supplier batch assertion** — corrected the test expectation: after a sale takes Supplier A's oldest lot and a return restores that same lot, Supplier B's untouched lot must still have 50 kg. It must not disappear.
3. **Legacy returned batch fixture** — the test now mirrors the historical `stock_ledger` row into `warehouse_stock_ledger`, exactly as the v3 migration backfills historical rows into Main Godown. The test previously inserted only the older ledger and then tried to sell from a batch that had no location balance.
4. **Named godown activation voice route** — generic aliases such as `godown`/`warehouse` no longer identify a specific warehouse. This prevents the words “active godown” from also matching the default “Main Godown” entry when the user says “Shop Store ko active godown set karo”. Specific names such as “Main Godown” remain matchable.

## Verification status

- Source and test edits were reviewed against the reported stack traces.
- The supplied log already shows `flutter analyze`: **PASS / No issues found**.
- The supplied log shows the previous test run: **120 passed, 4 failed**.
- The new patch has not been run through Flutter in this environment because Flutter/Dart/Android SDK are unavailable here. Run `flutter analyze`, `flutter test`, schema verification, and the ARM64 release build on the Windows machine before installation.
