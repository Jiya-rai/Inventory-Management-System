# Fix notes — source review and Android voice integration

## Report regression

The report and Home dashboard use the typed `created_at` DateTime column and aggregate daily totals in Dart with `Fmt.isoDay`. This avoids treating a nullable SQLite `strftime(...)` result as a non-null string or relying on a raw timestamp unit. Sale returns remain negative amounts, so daily totals are net of returns.

## Android / Shruti integration repair

The previous native bridge still called the older `needle.h` API even though the pinned Cactus 4.1.0 Android archive exposes the `cactus.h` C API. The overlay now has the matching Cactus JNI/Kotlin bridge, CMake target and Flutter MethodChannel provider. The microphone stays disabled until the native library is linked and the `.cact` model reports loaded.

## Privacy and lifecycle hardening

- Voice benchmark logs now contain timing and memory metrics only; they do not store transcript text. An earlier transcript-bearing benchmark CSV is removed on the next benchmark write.
- Audio retention remains off by default and only writes WAV files when the explicit Settings toggle is enabled.
- The Flutter voice screen cancels an active capture when the app leaves the foreground.
- A recognised utterance is still only text. A transaction remains a draft until the user reviews and confirms it.

## Verification boundary

This archive did not include the generated `android/` Gradle scaffold, and the editing environment has no Flutter/Dart SDK or Android NDK. Therefore Flutter analysis, Flutter tests, APK compilation and physical-device transcription have **not** been run here. The Cactus route must be treated as experimental until the ARM64 APK builds and passes the device acceptance tests in `docs/shruti_android_integration_guide.md`.


## Follow-up hotfix from Windows build log

- Replaced unsupported Dart RegExp inline `(?m)` modifiers with `multiLine: true`.
- Imported `package:flutter/foundation.dart` for `FlutterError` in the Shruti asset installer and awaited the model-install check.
- Made `setup.ps1` check native Dart/Flutter exit codes explicitly; Windows PowerShell 5.1 otherwise continued after the RegExp exception and printed a misleading success message.
- Removed the obsolete `lib/features/dashboard_screen.dart` left behind by merging an older archive. The active dashboard is `lib/features/dashboard/dashboard_screen.dart`.

The user's log showed `flutter test` passing (82 tests), but `flutter analyze` had 59 issues and the release build stopped at the missing `FlutterError` type. This hotfix addresses the errors directly evidenced by that log. A fresh analyze and ARM64 APK build are still required on the user's Windows/Android toolchain.

## Gradle Kotlin DSL recovery from the latest Windows build log

The latest user-side run confirms `flutter analyze` is clean and all 82 existing tests pass. The release build stopped before Gradle/NDK compilation because the earlier script used `String.replaceAll()` with `$1`; Dart treated `$1` as literal text and replaced the full `namespace` / `applicationId` declaration prefixes.

- Replaced both field rewrites with `replaceAllMapped()` and explicit `match.group(1)` prefix preservation.
- Added a safe recovery path for the exact two malformed `$1"com.nonentity.nonentity"` lines already written into `android/app/build.gradle.kts` (namespace before `defaultConfig`, applicationId inside it).
- Recovery handles LF and CRLF line endings and refuses ambiguous/multiple malformed field lines rather than silently guessing.
- Added regression tests for Kotlin DSL, Groovy DSL, rerun idempotency, and recovery of the previously corrupted Kotlin DSL file.

The new tests have been added to the source archive but could not be executed in this editing environment because the Flutter/Dart SDK is not installed here. Run `flutter test` on Windows after applying this patch.
