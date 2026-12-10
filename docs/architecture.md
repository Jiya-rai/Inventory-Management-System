# Application architecture

Smart Inventory is a single-device, offline-first Android application. The core inventory, billing and reporting flows use a local database; voice recognition is also intended to run on-device.

```text
Flutter UI
  |-- Riverpod / GoRouter
  |-- transaction engine / repositories
  |-- Drift local SQLite
  |-- voice command parser -> editable draft -> explicit confirmation
       |
       v
    MethodChannel
       |
       v
    Kotlin VoiceEngine
       |-- AudioRecord: mono 16 kHz PCM16, foreground-only
       |-- worker executor
       v
    C++ JNI -> Cactus 4.1.0 -> Shruti Hindi .cact -> transcript
```

## Key boundaries

- The database is the source of truth for business transactions.
- Speech recognition returns transcript text only; it cannot write to the database.
- No speech API or audio upload is part of the offline voice route.
- The process-global Cactus model is loaded once. It does not expose an unload operation.
- Optional WAV retention is explicitly controlled by the user in Settings.

## Source locations

| Layer | Location | Responsibility |
|---|---|---|
| UI | `lib/features/` | Screens and interactions |
| Domain | `lib/domain/` | Business models and enums |
| Data | `lib/data/` | Drift database and repositories |
| Application | `lib/application/` | Transaction engine, backup and exports |
| Voice parser | `lib/voice/nlp/` | Hindi/Hinglish parsing and safety guard |
| Native voice bridge | `android_overlay/app/src/main/` | Kotlin microphone/worker bridge and C++ JNI |
| Native engine header | `android_overlay/app/src/main/cpp/cactus/cactus.h` | Pinned Cactus 4.1.0 C ABI |

The generated Flutter `android/` platform scaffold is created/merged by `setup.ps1` and is not included in the source ZIP.
