import 'package:flutter_test/flutter_test.dart';

import '../../tool/configure_android.dart';

void main() {
  group('configureAndroidGradle', () {
    test('configures a Kotlin DSL file and is idempotent', () {
      const input = '''
plugins {
    id("com.android.application")
    id("dev.flutter.flutter-gradle-plugin")
}

android {
    namespace = "com.example.old"
    compileSdk = 35
    defaultConfig {
        applicationId = "com.example.old"
        minSdk = flutter.minSdkVersion
        targetSdk = flutter.targetSdkVersion
    }
    buildTypes {
        release { }
    }
}
''';
      final first = configureAndroidGradle(input, isKotlinDsl: true);
      expect(first, contains('id("org.jetbrains.kotlin.android")'));
      expect(first, contains('namespace = "com.nonentity.nonentity"'));
      expect(first, contains('applicationId = "com.nonentity.nonentity"'));
      expect(first, contains('minSdk = 24'));
      expect(first, contains('abiFilters += listOf("arm64-v8a")'));
      expect(first, contains('-DANDROID_STL=c++_shared'));
      expect(first, contains('path = file("src/main/cpp/CMakeLists.txt")'));
      expect(first, isNot(contains(r'$1')));

      final second = configureAndroidGradle(first, isKotlinDsl: true);
      expect(second, first);
    });

    test('recovers the two malformed capture-group lines from previous hotfix', () {
      const input = '''
plugins {
    id("com.android.application")
    id("org.jetbrains.kotlin.android")
}
android {
    \$1"com.nonentity.nonentity"
    compileSdk = 35
    defaultConfig {
        \$1"com.nonentity.nonentity"
        minSdk = 24
    }
    buildTypes {
        release { }
    }
}
''';
      final configured = configureAndroidGradle(input, isKotlinDsl: true);
      expect(configured, contains('    namespace = "com.nonentity.nonentity"'));
      expect(configured, contains('        applicationId = "com.nonentity.nonentity"'));
      expect(configured, isNot(contains(r'$1')));

      // PowerShell/Windows-generated Gradle files may use CRLF line endings.
      final windowsConfigured = configureAndroidGradle(
        input.replaceAll('\n', '\r\n'),
        isKotlinDsl: true,
      );
      expect(windowsConfigured, contains('namespace = "com.nonentity.nonentity"'));
      expect(windowsConfigured, contains('applicationId = "com.nonentity.nonentity"'));
      expect(windowsConfigured, isNot(contains(r'$1')));
    });

    test('configures Groovy DSL declarations', () {
      const input = '''
plugins {
    id 'com.android.application'
}
android {
    namespace 'com.example.old'
    compileSdk 35
    defaultConfig {
        applicationId 'com.example.old'
        minSdkVersion 23
    }
    buildTypes {
        release { }
    }
}
''';
      final configured = configureAndroidGradle(input, isKotlinDsl: false);
      expect(configured, contains('id "org.jetbrains.kotlin.android"'));
      expect(configured, contains('namespace "com.nonentity.nonentity"'));
      expect(configured, contains('applicationId "com.nonentity.nonentity"'));
      expect(configured, contains('minSdkVersion 24'));
      expect(configured, contains('abiFilters "arm64-v8a"'));
      expect(configured, contains('path file("src/main/cpp/CMakeLists.txt")'));
    });
  });
}
