# UI review and remaining product gaps

## Changes in this UI refresh

- Main navigation is now Home, Billing, Stock, Suppliers, More.
- Suppliers no longer sits only inside the More tools grid.
- Reports remain reachable from More and Home.
- Home has a shorter daily-work layout: today's sales and receipts, voice entry, four quick actions, balances to collect/pay, stock alerts, and recent activity.
- The large purple AI-style voice hero was removed. Voice entry now uses a light card, a clear engine readiness state and four common examples instead of a wall of command chips.
- The mic button is kept clear of the Billing screen's fixed confirmation bar.
- Inventory rows show a locally saved product photo if available, otherwise a consistent icon placeholder. Image changes are observed through the product row update stream.
- Supplier/customer list uses one title, with Add in the app bar; duplicate heading and bottom-right Add FAB were removed to avoid colliding with the global mic action.
- Product entry is shorter: compact optional photo, visible product name and voice aliases, optional barcode/tax/stock/opening details in collapsed sections, and a persistent Save action.
- More is less repetitive: Suppliers is not duplicated there and the repeated large voice banner was removed because the mic is globally available.
- Supplier route used by voice navigation points to the primary Suppliers tab.

## Product capability gaps to close before live-shop use

1. **Voice is not unrestricted natural language.** It uses on-device ASR plus a deterministic vocabulary/phrase parser. Unsupported phrasing, noisy speech and uncommon local names can fail. It has no wake word or background listening. New/edit master-data commands open the normal form; optional fields such as image, barcode, GST, batch, expiry and some invoice details still need review/input.
2. **Voice on the target phone is not yet accepted.** A successful ARM64 APK build only proves packaging/compilation. Offline Hindi/Hinglish transcription, command accuracy, repeat recordings, memory, heat and battery still need physical-device tests.
3. **Multi-godown is implemented in schema and core workflows, but needs acceptance testing.** The default Main Godown receives a one-time backfill of historic ledger movements. New locations start empty, and the user must explicitly transfer stock or record purchases there. Test location-specific product lists, transfers, returns, low-stock/expiry alerts and concurrent form/location changes before live use.
4. **Negative stock distorts costing.** When the owner enables selling below stock, the shortfall is recorded without a source batch and with zero cost. Profit/COGS for those sales is therefore incomplete until corrected. Keep this disabled for normal operation.
5. **Database at rest is not SQLCipher-encrypted.** Manual export backups use password-derived AES-256-GCM encryption, and auto-backups use a key in Android secure storage. That does not mean the live SQLite database file itself is encrypted. Android app sandboxing still applies, but app PIN is not database encryption.
6. **Reports are not full accounting.** The profit report subtracts recorded operating expenses from gross profit to show an estimate. It does not include costs that were never entered, depreciation, financing, tax adjustments or statutory accounting treatment, and is not a tax filing system.
7. **Hardware acceptance is pending.** Barcode scanning and receipt/PDF output exist in source, but camera permission behaviour, printer models, Bluetooth ESC/POS, paper widths and disconnect recovery need real-device testing.
8. **Backup recovery needs field tests.** Verify password-protected backup on a second phone, test a corrupted file, interrupted restore and post-restore stock/ledger reconciliation before relying on it as the only business record.
9. **No cloud sync or multi-user support.** The product is currently a local, single-device app. It has no live sync across phones or staff accounts.
10. **Import and operational controls are limited.** Guided product/customer/supplier import, purchase-order workflow, configurable stock reservation, recurring expenses and expense reversals are not present in the current core flow.

## Recommended next sequence

1. Run `flutter analyze`, `flutter test` and an ARM64 release build for this exact source ZIP.
2. Test on the target phone with a dummy shop: product photo, purchase from two suppliers at different rates, split sale across lots, supplier return, customer return to original lot, expired-stock sale prevention, partial payment and backup/restore.
3. Test the four visible voice examples with real saved product/party names in airplane mode. Confirm that every mutating action opens a complete editable draft and that cancelling it writes nothing.
4. Run multi-godown acceptance tests: migrate a real copy of an existing database, reconcile company totals against the sum of godowns, and test purchases, sales, returns and transfers on each location.
5. Decide whether the live database needs SQLCipher. Do not treat encrypted export backups or app PIN as a substitute.
