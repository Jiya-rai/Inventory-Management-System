# Shruti Hindi — Android Cactus integration

## What this project uses

This project now targets the **Cactus 4.1.0 C API** with the Shruti Hindi `shruti.cact` model. The Kotlin bridge captures mono 16 kHz PCM and calls `cactus_transcribe()` on a worker thread. No speech cloud, API key, network permission, or audio upload is used by this path.

Important distinction: the project's earlier JNI stub referenced `needle.h`, `needle_load()` and `needle_transcribe()`. The currently published Cactus 4.1.0 Android ARM64 package exposes `cactus.h`, `cactus_load()` and `cactus_transcribe()`. The JNI code has been updated to match that published header. This still needs compilation and testing with the downloaded archive on the target phone.

## Step 1 — install NDK and CMake

In Android Studio > SDK Manager > SDK Tools, install:

- Android SDK Command-line Tools
- NDK (Side by side)
- CMake 3.22.1
- Android SDK Platform Tools

Use `flutter doctor -v` and accept Android SDK licences.

## Step 2 — download the pinned runtime and model

From the Flutter project root, run in PowerShell 5.1:

```powershell
Set-ExecutionPolicy -Scope Process Bypass
.\tool\setup_shruti_assets_windows.ps1
```

The script downloads and verifies:

| File | Destination | SHA-256 |
|---|---|---|
| Cactus 4.1.0 Android ARM64 static library | `android_overlay/app/src/main/cpp/cactus/libcactus.a` | `ba543bb4305f7648120b97f7be57e230fc5432a6eb7bc416817d1f2f78a1f5fb` |
| Shruti Hindi model | `assets/models/shruti.cact` | `b189e954aaed4a9fd41acbad3ac05e486381e96325b22a4c695b9ea5153d7065` |

The C API header is included at `android_overlay/app/src/main/cpp/cactus/cactus.h` and matches the published Cactus 4.1.0 Android ARM64 header. The model is packaged through the existing `assets/models/` declaration in `pubspec.yaml`, then copied to app-private storage on first use. Audio benchmark CSVs only retain timing/memory metrics; WAV capture is written only when the user enables its setting.

The Cactus library download is pinned to upstream release revision `4e822c9036be2eb0e47ef556df32a818bb1572ef`; both downloaded binaries are SHA-256 checked before use. The setup script also syncs the static library into `android/app/...` when the Android scaffold already exists.

## Step 3 — generate/merge the Android platform

If the project has no `android/` folder, run:

```powershell
.\setup.ps1
```

This generates the Flutter Android scaffold and copies `android_overlay/app/` into it. If the Android folder already exists, running the setup script again updates the native bridge files; it does not touch Dart business data or the local database.

## Step 4 — build and check

Run from the project root, one command at a time:

```powershell
flutter pub get
flutter analyze
flutter test
flutter build apk --release --target-platform android-arm64
```

Install on the physical phone:

```powershell
adb install -r .\build\app\outputs\flutter-apk\app-release.apk
```

The APK is ARM64-only because the supplied native Cactus archive is for `arm64-v8a`. Other ABIs are deliberately not packaged rather than silently receiving a non-functional speech stub.

## Runtime flow

1. Opening Voice or refreshing Voice settings checks that the native library is linked.
2. The model is copied from Flutter assets to app-private storage and loaded once on a background executor.
3. The microphone button stays disabled until the model reports loaded successfully.
4. Microphone permission is requested only when the user starts voice entry.
5. Audio capture is mono, 16 kHz, PCM16, foreground-only, capped at 30 seconds, and automatically stops after detected silence.
6. The Kotlin bridge passes float PCM to `cactus_transcribe()` on the worker executor.
7. Flutter receives transcript text and passes it to the deterministic local parser. A transaction is only written after the user reviews and explicitly confirms the draft.

The Cactus API has no model unload call, so the model stays loaded for the app process lifetime. Replacing an already-loaded model requires restarting the app. The app clears its in-memory PCM buffer after copying it into the inference buffer. Audio clips are retained only when the user explicitly enables **Keep voice audio** in Settings.

## Physical-device acceptance test

Test on the target ARM64 Android phone, initially in airplane mode:

- Confirm Voice settings reports the engine ready only after the model loads.
- Deny microphone permission; the app must show a permission error and typed commands must continue to work.
- Grant permission and speak Hindi, Hinglish, and English product/supplier names.
- Verify silence auto-stop, manual stop, 30-second stop, app backgrounding, and repeated start/stop.
- Verify no sale, purchase, payment, supplier, or stock movement is committed by transcription alone.
- Check RAM, latency, audio quality, overheating and battery under realistic shop noise.

The upstream Shruti project lists its Android sherpa-onnx route as tested on a Galaxy F62, but says the Android Cactus C-library app route has not yet been built and run by the model authors. Treat this Cactus integration as a candidate implementation until the above build and device checks pass. If Cactus does not link or run on this device, use the official sherpa-onnx Android sample as the fallback route instead of guessing more native API signatures.

## Upstream references and licences

- Shruti: https://github.com/udgamlabs/shruti
- Shruti model/checksums: https://huggingface.co/udgamlabs/Shruti
- Cactus 4.1.0 Android ARM64: https://huggingface.co/Cactus-Compute/cactus/tree/main/releases/4.1.0/android-arm64
- API header: https://huggingface.co/Cactus-Compute/cactus/blob/main/releases/4.1.0/android-arm64/cactus.h
- Shruti and Cactus are published under Apache-2.0; include the upstream LICENSE/NOTICE text with any redistributed app binary.
