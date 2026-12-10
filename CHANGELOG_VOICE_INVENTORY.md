# Smart Inventory — voice & inventory upgrade

This source update builds on the existing local Flutter/Drift project. It does not include the generated Windows `android/` Gradle scaffold or compiled APK.

## Included

- Multi-product voice transaction drafts: each spoken item retains its own product, quantity, unit and rate. Unknown items remain visible for manual matching.
- Review cards show saved local product photos where available, item totals, party selection, payment method, overall totals, and edit controls.
- Explicit final confirmation is required before sales, purchases, returns, stock changes or standalone payments are written.
- Supplier stock view shows each supplier's live remaining lots. Supplier purchase history retains original purchase lots, including exhausted lots, invoice, quantity received, remaining quantity, received date, rate and expiry.
- Sales issue from non-expired stock using FEFO (earliest valid expiry first); FIFO is the deterministic tie-breaker and fallback where no expiry exists.
- Purchase returns require the original supplier's selected batch. Customer sale returns require the original sold batch and cannot exceed the customer's still-returnable quantity; returned stock goes back to the same source batch.
- Legacy unlinked sale-return entries are conservatively allocated against oldest sold lots so they cannot be returned twice after updating.
- Voice routes navigation, supported read-only queries, create/edit forms, and editable payment drafts. Query phrases such as "kitna dena baaki hai" are treated as read-only balance questions rather than a payment instruction.
- Cart safety tracks supplier/customer kind independently from an undecided voice transaction type and clears a mismatched party before confirmation.
- Voice answer data and local product-photo futures are cached for stable rendering.

## Verification and limits

- Relative Dart import/part paths were checked: no missing relative URI found.
- The sale-return repository and engine SQL were executed against an in-memory SQLite regression scenario covering a legacy return batch that is later resold and returned again.
- Flutter/Dart SDK and Android NDK are not available in the source-editing environment. No fresh `flutter analyze`, `flutter test`, APK build, or physical-device speech test is claimed for this update.
- Shruti/Cactus speech must still be tested on the user's ARM64 phone in airplane mode. Offline ASR transcript accuracy and the deterministic command parser are separate things; all financial/stock changes require user review and confirmation.
- Voice is vocabulary-based, not unrestricted natural-language AI. Master-data create/edit commands open the normal forms with a spoken name prefilled; optional details such as product photo, batch number, expiry, invoice reference and discount still need manual review/entry where the screen requests them.


## Mobile usability refresh

- Changed the persistent navigation to Home, Billing, Stock, Suppliers and More. Supplier accounts are a primary workflow rather than hidden under More.
- Rebuilt Home around daily operations and removed the oversized purple AI hero and redundant dashboard panels.
- Added local product photo thumbnails to the stock list and clearer stock/price hierarchy.
- Shortened product entry: compact photo, visible voice aliases, optional expandable barcode/tax/threshold/opening fields and a fixed Save action.
- Simplified More and removed duplicate voice/supplier entry points.
- Corrected the dashboard digital-collection total to include UPI, bank and card, with an explicit Digital label.


## Multi-godown, transfer and operating expense revision

- Added schema version 3 with `Main Godown` as the default location and an idempotent backfill of legacy stock movements.
- Added location-aware stock balances, batch lots, POS availability, low-stock and expiry alerts. Transaction forms capture the active godown when opened and the engine rejects a location that has since been deactivated.
- Added atomic single-lot godown transfers. Each transfer reduces/increases the source/destination location ledgers, adds matching net-zero company-ledger entries, preserves the exact batch and supplier origin, blocks insufficient stock and is retry-safe by UUID.
- Godown creation and active-location changes now write their audit records in the same SQLite transaction as the master/settings write.
- Added expense capture (category, amount, payment mode, note) with mandatory confirmation and estimated net-profit reporting (gross profit less recorded expenses only).
- Added voice routes for expense drafts, transfer drafts, godown creation, named godown stock queries and confirm-before-activate location switching. Unknown/ambiguous transfer direction does not auto-select a location or unrelated product.
- Added repository and parser regression tests plus `tool/verify_inventory_schema.py` for SQLite migration/ledger smoke checks.
- Python SQLite smoke and relative import path checks passed here. Flutter/Dart/Android build and physical phone ASR were not run in this environment.
