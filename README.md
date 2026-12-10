# Smart Inventory — offline-first Flutter app

A standalone, local-first inventory and billing foundation for general retail businesses. It is not tied to one industry and does not require a cloud account for core use.

## Included in this source archive

- Flutter UI, five-tab mobile navigation (Home, Billing, Stock, Suppliers, More), compact stock/product forms and shared visual system.
- Drift/SQLite local database, repositories and transaction engine.
- Product catalogue, stock ledger and inventory screens.
- POS billing and purchase entry flows.
- Supplier/customer records, balances, ledger and payment screens.
- Multi-godown location ledger, active-location stock, original-lot transfers and supplier-source preservation.
- Basic operating expenses and estimated net-profit reporting.
- Reports, backup/export utilities, settings and PIN screens.
- Hindi/Hinglish command parsing, vocabulary management, voice-driven navigation/read-only queries, editable transaction/payment/expense/transfer drafts and review-before-commit flow.
- Android native overlay for microphone capture and the Cactus/Shruti bridge.

## Important boundaries

This archive is source code, not a verified production release. It does not include the full generated Flutter `android/` platform folder, the downloaded Cactus static library, or the 29.5 MB Shruti model binary. Use `setup.ps1` to generate Android files only when the platform folder is missing, or merge the native overlay into an existing Android scaffold and `tool/setup_shruti_assets_windows.ps1` to download the pinned engine/model binaries with SHA-256 verification.

The native Cactus bridge is now aligned to the published Cactus 4.1.0 header, but it has not been compiled or exercised on the target phone from this environment. The microphone remains unavailable when the runtime/model is missing or fails to load. Manual text entry remains available.

The database and transaction workflows also need full local-device acceptance before being used as the only record of live business data. See `BUILD_STEPS.md`, `docs/STATUS.md`, `docs/implementation_status.md` and `docs/ui_review_and_remaining_gaps.md` for verification status, schema changes, UX changes and current limitations. Schema version 3 backfills existing stock into `Main Godown`; additional godowns start empty until new purchases or transfers are posted.

## Requirements

- Flutter stable and a compatible Dart SDK (`flutter --version`).
- Android Studio / Android SDK, Android SDK Platform Tools, NDK (Side by side), and CMake 3.22.1.
- A physical ARM64 Android device for microphone and native inference testing.

## Quick setup (Windows PowerShell 5.1)

```powershell
Set-ExecutionPolicy -Scope Process -ExecutionPolicy Bypass
.\setup.ps1
.\tool\setup_shruti_assets_windows.ps1
flutter pub get
flutter analyze
flutter test
python tool/verify_inventory_schema.py
flutter build apk --release --target-platform android-arm64
```

For the order above, the Android scaffold is generated and the native overlay is merged first; the asset script then downloads and syncs the engine archive/model. The script can also be run before `setup.ps1`.

## Offline voice safety

The speech engine returns transcript text only. It does not directly write stock, bills, payments, parties or supplier balances. The local parser creates an editable transaction draft; only the user's explicit confirmation saves the transaction. Voice recognition quality must be checked with the real products, names and background noise of the shop.
