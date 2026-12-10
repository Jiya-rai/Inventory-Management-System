# Android platform settings

`setup.ps1` / `setup.sh` generate the standard Flutter Android scaffold and merge the files under `android_overlay/app/` into `android/app/`.

`tool/configure_android.dart` then applies the matching settings to `android/app/build.gradle.kts`:

- namespace/application ID: `com.nonentity.nonentity` (kept stable to avoid changing an existing install's identity)
- Kotlin Android plugin
- `minSdk = 24`
- ARM64-only native packaging (`arm64-v8a`), matching the supplied Cactus 4.1.0 archive
- CMake 3.22.1 and the shared NDK C++ runtime

The CMake target builds an explicit stub when `libcactus.a` is absent. The app remains usable for manual entry, but offline speech is disabled until the verified engine and model are installed.
