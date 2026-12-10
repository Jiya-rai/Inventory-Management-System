# Smart Inventory — Android build and voice setup

## 1. Install build tools

Install Flutter stable, Android Studio, Android SDK Command-line Tools, Android SDK Platform Tools, NDK (Side by side), and **CMake 3.22.1**. Run:

```powershell
flutter doctor -v
```

Accept Android SDK licences and resolve all Android toolchain errors before building.

## 2. Generate/merge the Android platform

This archive intentionally does not contain the generated `android/` Gradle wrapper/platform folder. From the project root, run:

```powershell
Set-ExecutionPolicy -Scope Process -ExecutionPolicy Bypass
.\setup.ps1
```

The script runs `flutter create --platforms=android` only when the Gradle scaffold is missing, merges `android_overlay/app/` into `android/app/`, applies the Kotlin/namespace/minSdk/ARM64/CMake settings, fetches Flutter packages, and regenerates Drift code.

It is safe to re-run after Android files have been deleted or regenerated. It keeps the current package identity `com.nonentity.nonentity`; changing that identity would be a separate app migration. The current setup script also repairs the two malformed `$1"com.nonentity.nonentity"` Gradle lines left by the previous setup-script version, so it can recover the `namespace` and `applicationId` declarations instead of requiring a manual edit.

## 3. Download Cactus and Shruti (optional offline voice feature)

Run:

```powershell
.\tool\setup_shruti_assets_windows.ps1
```

This downloads the pinned Cactus 4.1.0 Android ARM64 `libcactus.a` and Shruti Hindi `shruti.cact`, verifies both SHA-256 hashes, and syncs the library into `android/app` when that folder exists. The header and CMake/JNI source are already included in `android_overlay/`.

The model is bundled through the existing Flutter asset declaration in `pubspec.yaml`, then copied to app-private storage on first voice setup. It adds about 29.5 MB to the application package. The static native library is about 2.82 MB.

If the engine archive is absent, CMake deliberately builds a stub. The rest of the app can still build for manual entry, but the Voice screen must report that the native engine is missing and keep the microphone disabled.

## 4. Run checks

Run each command separately so the first failure is visible:

```powershell
flutter pub get
dart run build_runner build
flutter analyze
flutter test
python tool/verify_inventory_schema.py
```

The source includes regression tests for Kotlin DSL/Groovy Gradle configuration, voice routing, lot-preserving godown transfers and expense actions. The Python standard-library smoke script exercises the schema's actual raw DDL/index lists, backfill idempotency and transfer/expense invariants; it does not replace `flutter test`.

## 5. Build and install the ARM64 APK

```powershell
flutter build apk --release --target-platform android-arm64
adb install -r .\build\app\outputs\flutter-apk\app-release.apk
```

The native runtime supplied here is **arm64-v8a only**; the Android Gradle configuration intentionally packages only that ABI. The generated project uses local/debug signing unless you configure your own release keystore.

## 6. Voice acceptance test

Follow `docs/shruti_android_integration_guide.md`. Test in airplane mode on the physical device. Confirm model initialization, permission denial/grant, Hindi/Hinglish commands, manual stop, silence stop, 30-second cap, app backgrounding and repeated recordings. Review transcript and transaction draft; do not skip user confirmation.

The upstream Shruti authors document Android testing for the sherpa-onnx sample, but do not report building/running a full Cactus C-library Android app. Therefore the local Cactus JNI implementation still requires an actual ARM64 build and device validation before it can be called working.

## 7. Production safeguards

Do not use the app as the sole record of a live shop until `flutter analyze`, all tests, backup/restore checks, transaction reconciliation, and the target-device acceptance checks pass. Configure a private signing keystore before distributing an APK.


## Latest Windows test-log fixes

See `PATCH_FROM_TEST_LOG.md` for the four fixes applied after the 25 Nov test run (product-photo SQL binding, supplier-lot assertion, migrated legacy-return fixture, and voice godown-name disambiguation).
