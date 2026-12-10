# Delivery status

## Source and build boundary

The supplied archive contains the Flutter/Dart project and an `android_overlay/`, but **not** the generated Flutter `android/` Gradle scaffold, IDE metadata, `.dart_tool/` or `build/` outputs. `setup.ps1` generates/merges the Android platform scaffold. This edit environment does not have Flutter/Dart or the Android NDK, so `flutter analyze`, `flutter test`, Gradle/APK compilation and device tests were not run here. The standalone Kotlin native wrapper compiled, C++ JNI source passed a host syntax-only check against the checked-in Cactus header, and relative Dart import references were checked; these checks do not replace an Android build.

## Existing Flutter work retained

- Mobile-first light business UI and bottom navigation.
- Dashboard, billing, inventory, product details, stock alerts and ledger screens.
- Supplier/customer screens, party ledger and payments.
- Reports, backup/export, PIN and settings screens.
- Drift-backed local database and transaction logic.
- Hindi/Hinglish parser, voice vocabulary and editable confirmation draft.

These are source-level capabilities from the archive, not a claim that a release APK has passed QA. See feature modules/tests for actual implementation details.

## Android/Shruti work in this revision

- Replaced the stale Needle JNI calls with the published Cactus 4.1.0 C API: `cactus.h`, `cactus_load`, `cactus_transcribe`, `cactus_last_error` and `cactus_set_threads`.
- Added the official Cactus header to the overlay and aligned CMake to link `libcactus.a` for `arm64-v8a`.
- Added a pinned setup script that downloads the Android ARM64 archive and Shruti Hindi `.cact` model and verifies SHA-256 before use.
- Model loading and inference stay on a worker executor; microphone capture uses mono 16 kHz PCM and is foreground-only.
- Added deterministic stop/cancel handling, 30-second cap, audio-buffer clearing, and native-loaded status.
- The Voice screen only enables the microphone after native engine linkage and model loading succeed. Speech still returns text only and requires explicit review/confirmation before any transaction write.
- Optional WAV retention remains off by default and is controlled by the Settings toggle. Benchmark CSVs store metrics only; transcript text is not logged.

## Not verified / release blockers

1. The downloaded `libcactus.a` and `shruti.cact` are not included in the source archive; run the setup script on Windows.
2. The JNI bridge has not been compiled against Android NDK in this environment.
3. The upstream Shruti maintainers state that their Android sherpa-onnx path has been tested, but a complete Cactus C-library Android app has not yet been built/run by them. This project's Cactus route is therefore still experimental until target-device tests pass.
4. Flutter analyze/tests and a physical ARM64 APK build remain unrun because Flutter/Dart are not installed in this edit environment.
5. Database business workflows, backup/restore and accounting correctness still need realistic data/device QA before commercial use.

## Next verification sequence

1. Run `setup.ps1`, then `tool/setup_shruti_assets_windows.ps1`.
2. Run `flutter pub get`, Drift generation, `flutter analyze` and `flutter test`.
3. Build `flutter build apk --release --target-platform android-arm64`.
4. Install on the target phone and test offline transcription, microphone lifecycle, parser confidence and transaction confirmation.
5. Measure memory, latency, temperature and accuracy with real shop speech.

## Multi-godown and expense update

- Added schema v3 location tables and a repeat-safe backfill of existing stock into `Main Godown`.
- Purchases, sales, returns and stock adjustments are pinned to the active location captured when the transaction form opens.
- Batch-preserving transfers update source and destination godown ledgers plus net-zero company stock ledger rows in one transaction. Transfer retries with the same UUID and same payload are safe; reusing the UUID for different payload is rejected.
- Added basic immutable operating-expense capture and estimated net-profit reporting. This remains management reporting, not full accounting.
- Added voice intents for expense drafts, godown creation, location-wise stock questions, stock transfer drafts and confirm-before-switching active location.
- Warehouse create/activate writes and their audit records are transactional, so a failed audit insert cannot leave a partial master-data operation.
- Python SQLite migration/ledger smoke and relative Dart import/part checks passed. Flutter/Dart tests, Gradle build and physical-device voice acceptance still need to be run on Windows.

## Latest mobile UI usability patch

- Five primary destinations: Home, Billing, Stock, Suppliers, More. The supplier list is now directly reachable, with Add in its app-bar action.
- Home is trimmed to daily sales/collections, quick actions, receivables/payables, stock alerts and recent activity. Digital collections include UPI, bank and card, labelled separately from cash.
- Stock list includes local photo thumbnails, stock state, readable units/quantity, search, low/out filters, barcode scan and ledger shortcuts.
- Product entry now uses a compact photo row, keeps voice aliases visible, collapses optional barcode/tax/stock/opening fields and pins Save at the bottom.
- More removes duplicate supplier/voice launchers; the global voice control remains on main tabs and Billing has its own voice entry.
- An integration smoke assertion now checks all five navigation destinations.

The latest UI patch is source-only in this archive. The environment used to edit it does not have Flutter/Dart; run `flutter analyze`, `flutter test` and an ARM64 release build on Windows before installing this revision.
