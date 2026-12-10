# One-time project setup (Windows PowerShell). Run from the project folder: .\setup.ps1
$ErrorActionPreference = "Stop"

if (-not (Test-Path "tool")) { New-Item -ItemType Directory -Path "tool" | Out-Null }

# Keep an existing Android scaffold intact. Generate it only when this archive
# is extracted without the platform folder (or the folder is incomplete).
$HasAndroidGradle = (Test-Path "android\app\build.gradle.kts") -or (Test-Path "android\app\build.gradle")
if (-not $HasAndroidGradle) {
  Copy-Item pubspec.yaml tool\pubspec.yaml.bak -Force
  flutter create --platforms=android --org com.nonentity --project-name nonentity .
  if (-not (Select-String -Path pubspec.yaml -Pattern "flutter_riverpod" -Quiet)) {
    Copy-Item tool\pubspec.yaml.bak pubspec.yaml -Force
  }
} else {
  Write-Host "Existing Android Gradle scaffold found; keeping it and applying the project overlay." -ForegroundColor Cyan
}

# Merge the native microphone/JNI bridge and manifest permissions.
New-Item -ItemType Directory -Force -Path android\app | Out-Null
Copy-Item -Path android_overlay\app\* -Destination android\app\ -Recurse -Force

# Remove files from the earlier Sherpa/Needle experiment so stale classes or
# a stale AAR cannot be accidentally picked up by Gradle or CMake.
$LegacyPaths = @(
  "android\app\src\main\cpp\needle_jni.cpp",
  "android\app\src\main\cpp\needle",
  "android\app\src\main\kotlin\com\nonentity\voice\NeedleNative.kt",
  "android\app\libs\sherpa-onnx-2.0.1.aar",
  "android\app\src\main\assets\silero_vad.onnx",
  "android\app\src\main\assets\models\hi"
)
foreach ($LegacyPath in $LegacyPaths) {
  if (Test-Path $LegacyPath) { Remove-Item -LiteralPath $LegacyPath -Recurse -Force }
}

# Remove the obsolete pre-folder dashboard file left by older archive merges.
# The active screen is lib/features/dashboard/dashboard_screen.dart and is imported by the router.
$ObsoleteDashboard = "lib\features\dashboard_screen.dart"
if (Test-Path $ObsoleteDashboard) {
  Remove-Item -LiteralPath $ObsoleteDashboard -Force
  Write-Host "Removed obsolete dashboard file: $ObsoleteDashboard" -ForegroundColor Yellow
}

# Keep only the Cactus CMake/JNI path; support Groovy and Kotlin Gradle DSL.
# Windows PowerShell 5.1 does not automatically stop on native non-zero exit codes.
dart tool\configure_android.dart
if ($LASTEXITCODE -ne 0) { throw "Android Gradle configuration failed (exit code $LASTEXITCODE)." }

flutter pub get
if ($LASTEXITCODE -ne 0) { throw "flutter pub get failed (exit code $LASTEXITCODE)." }

dart run build_runner build
if ($LASTEXITCODE -ne 0) { throw "Drift code generation failed (exit code $LASTEXITCODE)." }

Write-Host ""
Write-Host "Android platform and Cactus JNI source overlay configured." -ForegroundColor Green
Write-Host "For offline Shruti recognition, run .\tool\setup_shruti_assets_windows.ps1 to download the verified ARM64 Cactus library and Shruti model; see BUILD_STEPS.md."
Write-Host "Then run: flutter analyze; flutter test; flutter build apk --release --target-platform android-arm64"
