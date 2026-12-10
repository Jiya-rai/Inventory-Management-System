# Shruti Android integration handoff

The JNI implementation is aligned to the published Cactus 4.1.0 C header. Before changing native calls, read `docs/shruti_android_integration_guide.md` and compare `android_overlay/app/src/main/cpp/cactus/cactus.h` with the pinned upstream header.

Important constraints:

- Do not reintroduce `needle.h`, `needle_load()` or `needle_transcribe()`; the checked-in header is the Cactus 4.1.0 API (`cactus_load`, `cactus_transcribe`).
- Keep Flutter's `MainActivity` and MethodChannel `com.nonentity/voice`.
- Keep inference/model loading off the Android UI thread.
- Capture mono 16 kHz PCM; do not add cloud ASR, telemetry, or audio upload.
- Do not enable the mic until `status.loaded == true`.
- Transcription returns text only. Voice parsing must lead to an editable confirmation draft; it must never commit a transaction automatically.
- Do not claim Android Cactus integration is production-tested until an ARM64 APK and physical-device acceptance tests pass.
