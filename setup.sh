#!/usr/bin/env bash
# One-time project setup (macOS / Linux). Run from the project folder: bash setup.sh
set -e
mkdir -p tool
if [[ ! -f android/app/build.gradle.kts && ! -f android/app/build.gradle ]]; then
  cp pubspec.yaml tool/pubspec.yaml.bak
  flutter create --platforms=android --org com.nonentity --project-name nonentity .
  if ! grep -q "flutter_riverpod" pubspec.yaml; then cp tool/pubspec.yaml.bak pubspec.yaml; fi
else
  echo "Existing Android Gradle scaffold found; keeping it and applying the project overlay."
fi
mkdir -p android/app
cp -R android_overlay/app/. android/app/
rm -f android/app/src/main/cpp/needle_jni.cpp
rm -rf android/app/src/main/cpp/needle
rm -f android/app/src/main/kotlin/com/nonentity/voice/NeedleNative.kt
rm -f android/app/libs/sherpa-onnx-2.0.1.aar
rm -f android/app/src/main/assets/silero_vad.onnx
rm -rf android/app/src/main/assets/models/hi
# Remove the obsolete pre-folder dashboard file left by older archive merges.
rm -f lib/features/dashboard_screen.dart
dart tool/configure_android.dart
flutter pub get
dart run build_runner build

echo
echo "Android platform and Cactus JNI source overlay configured."
echo "For offline Shruti recognition, run the PowerShell asset script on Windows or follow docs/shruti_android_integration_guide.md."
echo "Then run: flutter analyze && flutter test && flutter build apk --release --target-platform android-arm64"
