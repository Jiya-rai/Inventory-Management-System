# Implementation status — current source review

## Implemented in this source tree

- Offline-first Flutter application shell, local Drift/SQLite database, migrations, repositories and transaction engine. Money is stored in integer paise and quantities in integer milli-units.
- Product catalogue, categories, aliases, barcode, multiple units, local compressed product photos, low-stock thresholds and product detail screens.
- Stock ledger and batch-level inventory. Purchase lines create batches; supplier provenance is recovered from each batch's originating purchase transaction. Product-level batch lists and supplier-level current lots / full purchase-lot history are available.
- Sales consume unexpired inventory using FEFO (earliest expiry first); FIFO is the deterministic tie-breaker and is used when no expiry is available. Expired stock is excluded from normal sales.
- Supplier purchase history, supplier-wise remaining lots, purchase invoice linkage, customer/supplier balances, payments and ledger views. Supplier stock is company-wide across all godowns; product stock screens show the currently active godown.
- Purchase returns must select an original lot from the selected supplier. Sale returns must select an original lot previously sold to the selected customer, and the engine restores stock to that same lot. A return cannot exceed the customer's still-returnable quantity. Historical unlinked sale-return quantities are conservatively allocated to the customer's oldest sold lots first.
- POS sales, multi-line purchases, returns, stock adjustments, damage/expiry write-offs, receipts/PDF export, reports, spreadsheet export, encrypted backup/restore and PIN/settings flows.
- Offline Hindi/Hinglish voice command router for navigation, opening/editing product and party forms, product/supplier/customer read-only questions, reports, expense drafts, godown stock queries, active-godown change confirmation, stock-transfer drafts and payment drafts. Financial and stock actions route to editable forms/confirmation; no transaction is committed from the microphone callback.
- Multi-product voice drafts preserve each product's own quantity, unit and rate. The review screen displays locally stored product photos where available, editable lines, totals, party suggestions, payment choice and an explicit **Confirm & save** action. An unrecognised line remains visible for manual product selection rather than being silently dropped.
- Product images are stored locally in SQLite and included in database backup. Voice processing does not download product images or call a remote image service.


## Mobile usability refresh

- Main navigation is Home, Billing, Stock, Suppliers and More; suppliers are no longer hidden in a secondary menu. A compact global mic action is available on non-billing tabs, while Billing retains its fixed total/confirmation area and its in-screen voice entry.
- Home has been reduced to the daily essentials: net sales today, cash/digital collections, voice entry, common actions, receivables/payables, stock alerts and recent activity. Detailed charts and exports remain under Reports.
- Product list rows show local saved photos, readable available quantity, sale price and a stock-state label.
- Product creation uses a compact photo control, keeps voice aliases visible, moves barcode/tax/stock/starting-stock settings into optional expandable sections, and keeps Save available at the bottom of the screen.
- More no longer duplicates the global voice launcher or the primary Suppliers tab.
- Cash/digital dashboard figures are collections for the day; the digital figure includes UPI, bank and card payments. They should not be read as a reconciliation report.

## Multi-godown and operating expenses added in this revision

- Schema version 3 adds `warehouses`, `txn_warehouse`, `warehouse_stock_ledger`, `warehouse_transfers`, `warehouse_transfer_lines` and `expenses`.
- On upgrade, every pre-existing stock-ledger movement is backfilled into the default `Main Godown` exactly once using unique `source_ledger_id`. Existing stock is not duplicated; additional godowns start with no stock until a transfer or purchase is posted there.
- Purchases, sales, returns and adjustments record against the active godown captured when the entry screen opens. The selected location is shown in the transaction form and revalidated before posting.
- Transfers move one selected original batch/lot between two active godowns in a single SQLite transaction. They create both location-ledger rows and net-zero company-ledger rows, preserve the original batch/supplier source, reject insufficient source quantity, and are idempotent by transfer UUID.
- Product lists, product batches, low-stock/expiry alerts and POS availability are scoped to the active godown. Supplier lot totals and supplier purchase history remain company-wide.
- Operating expenses are stored in a separate immutable expense ledger and are subtracted from gross profit to show estimated net profit. This is not a full P&L, GST return or statutory accounting system.
- Voice can open expense drafts, godown creation/transfer forms, read a named godown's stock and ask for an active-godown change. A single godown name in a transfer request is treated as direction-ambiguous and is not auto-selected.

## Important limits

- The multi-line voice parser is deterministic and vocabulary-based. Recognition/interpretation accuracy depends on the ASR transcript, product aliases, unit vocabulary and the user checking the review screen. A parser dataset score is not a guarantee of correct real-world speech recognition.
- The Cactus/Shruti native Android route has source integration and previously produced an ARM64 APK on the user's Windows machine, but real-device Hindi/Hinglish transcription still requires acceptance testing on the target phone in airplane mode.
- Thermal printer compatibility, interrupted restore recovery, backup transfer to a second physical phone and long-running shop use need real-device acceptance testing.
- No cloud sync, multiple-user tenancy or remote access is included. This is a local single-device application.

## Verification boundary

The source-editing environment used for this patch does not have Flutter/Dart or Android NDK. Therefore no fresh `flutter analyze`, `flutter test`, Gradle build or phone test is claimed for this patch. Run the commands in `BUILD_STEPS.md` on the Windows development machine before using live shop records.

## Voice and return safety follow-up

- The cart now tracks the selected party kind independently of transaction type. If an undecided voice draft is later set to a sale while it contains a supplier match (or the reverse), the incompatible account is cleared before confirmation.
- Read-only payable/receivable questions take priority over payment verbs. For example, "Sharma Traders ko kitna dena baaki hai" opens the supplier balance result; "Sharma Traders ko 5000 rupaye diye UPI se" opens an editable payment draft.
- Voice answer queries hold a stable Future and cache local photo loads so a result screen does not repeatedly re-run its database query on rebuild.

## Voice capability boundary

- Voice supports known local commands and vocabulary; it is not a general-purpose conversational agent. Product/customer/supplier create and edit commands open the normal forms (with the spoken record name prefilled), while other master-data fields still need review and entry in that form.
- Purchase batch number, expiry date, discount, invoice reference and some optional fields remain editable in the confirmation/form UI rather than reliably extracted from speech. They must not be inferred from an uncertain transcript.
- The user must inspect the transcript and structured preview. Product photos are local saved photos only; no online image search is performed by voice.


## Remaining workflow gaps from the latest audit

- Product variants (size/colour/model), per-unit IMEI/serial/warranty tracking and reserved stock are not implemented.
- Product creation and opening-stock posting remain separate operations; if opening-stock posting fails, the product can exist without the expected opening quantity. Verify/retry before live use.
- Purchase orders and guided bulk import are not implemented.
- Expense capture is basic: no budgets, recurring expenses, reversal/void workflow or full expense-ledger reconciliation. Net profit is an estimate from only expenses entered in this app.
- Keep negative stock disabled: negative shortfalls receive zero source cost and can distort gross profit until corrected.
- Manual backup files are encrypted, but the live SQLite database is not SQLCipher-encrypted.


## New regression coverage in source

- `test/repositories/warehouse_repository_test.dart` covers original-lot transfer, source supplier preservation, company-total conservation, duplicate transfer retry, same-location rejection and insufficient source quantity.
- `test/voice/assistant_router_test.dart` covers basic expense drafts, named godown stock query, active-godown change routing and two-godown transfer intent routing.
- `tool/verify_inventory_schema.py` applies the exact raw DDL/index lists from `app_database.dart` to a representative SQLite core schema and checks legacy backfill idempotency, transfer quantity conservation, supplier provenance, expense insertion, immutability triggers and foreign keys. Run it with `python tool/verify_inventory_schema.py`.
- The Python SQLite smoke passed in the editing environment. It is not a substitute for Drift/Flutter tests or a physical-device acceptance run.
