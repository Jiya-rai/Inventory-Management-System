import 'dart:io';

/// Applies settings for the optional Cactus/Shruti Android JNI bridge.
/// Supports both Kotlin DSL and Groovy Flutter Android templates.
/// Safe to run repeatedly after `flutter create`.
String configureAndroidGradle(String source, {required bool isKotlinDsl}) {
  final kotlinPluginPresent = RegExp(
    r'''id\s*\(?\s*['"](?:org\.jetbrains\.kotlin\.android|kotlin-android)['"]''',
  ).hasMatch(source);
  if (!kotlinPluginPresent) {
    final pluginMarker = RegExp(
      r'''^[ \t]*id[ \t]*\(?[ \t]*['"]com\.android\.application['"][ \t]*\)?[ \t]*\r?$''',
      multiLine: true,
    );
    if (!pluginMarker.hasMatch(source)) {
      throw const FormatException(
        'Could not find the Android application plugin declaration.',
      );
    }
    final kotlinPlugin = isKotlinDsl
        ? '    id("org.jetbrains.kotlin.android")'
        : '    id "org.jetbrains.kotlin.android"';
    source = source.replaceFirstMapped(
      pluginMarker,
      (match) => '${match.group(0)}\n$kotlinPlugin',
    );
  }

  final defaultConfigMatch = RegExp(r'defaultConfig\s*\{').firstMatch(source);
  if (defaultConfigMatch == null) {
    throw const FormatException('Could not find the defaultConfig block.');
  }

  // Recovery for the previous hotfix regression. Dart's String.replaceAll
  // did not expand the `$1` capture reference in the replacement string, so
  // that version could leave lines such as `$1"com.nonentity.nonentity"`.
  // The namespace is before defaultConfig; applicationId is inside it.
  final brokenFieldLine = RegExp(
    r'''^([ \t]*)\$1[ \t]*["'][^"']+["'][ \t]*\r?$''',
    multiLine: true,
  );
  var recoveredNamespace = 0;
  var recoveredApplicationId = 0;
  source = source.replaceAllMapped(brokenFieldLine, (match) {
    final isNamespace = match.start < defaultConfigMatch.start;
    if (isNamespace) {
      recoveredNamespace++;
    } else {
      recoveredApplicationId++;
    }
    final field = isNamespace ? 'namespace' : 'applicationId';
    final assignment = isKotlinDsl ? ' = ' : ' ';
    return '${match.group(1)}$field$assignment"com.nonentity.nonentity"';
  });
  if ((recoveredNamespace > 0 || recoveredApplicationId > 0) &&
      (recoveredNamespace != 1 || recoveredApplicationId != 1)) {
    throw FormatException(
      'Found malformed Gradle field lines, but could not safely identify '
      'exactly one namespace and one applicationId (recovered namespace: '
      '$recoveredNamespace, applicationId: $recoveredApplicationId).',
    );
  }

  // Use replaceAllMapped so capture groups are expanded by Dart itself. Do
  // not use a replacement string containing `$1` here.
  final namespacePattern = RegExp(
    r'''^([ \t]*namespace[ \t]*(?:=)?[ \t]*)["'][^"']+["']''',
    multiLine: true,
  );
  final applicationIdPattern = RegExp(
    r'''^([ \t]*applicationId[ \t]*(?:=)?[ \t]*)["'][^"']+["']''',
    multiLine: true,
  );
  if (namespacePattern.allMatches(source).length != 1) {
    throw const FormatException(
      'Expected exactly one namespace declaration in android/app Gradle file.',
    );
  }
  if (applicationIdPattern.allMatches(source).length != 1) {
    throw const FormatException(
      'Expected exactly one applicationId declaration in android/app Gradle file.',
    );
  }
  source = source.replaceAllMapped(
    namespacePattern,
    (match) => '${match.group(1)}"com.nonentity.nonentity"',
  );
  source = source.replaceAllMapped(
    applicationIdPattern,
    (match) => '${match.group(1)}"com.nonentity.nonentity"',
  );

  source = source.replaceAllMapped(
    RegExp(
      r'^([ \t]*minSdk(?:Version)?[ \t]*(?:=)?[ \t]*)[^\n]+',
      multiLine: true,
    ),
    (match) => '${match.group(1)}24',
  );

  if (!source.contains('abiFilters')) {
    final abiBlock = isKotlinDsl
        ? 'defaultConfig {\n        ndk { abiFilters += listOf("arm64-v8a") }'
        : 'defaultConfig {\n        ndk { abiFilters "arm64-v8a" }';
    source = source.replaceFirst(RegExp(r'defaultConfig\s*\{'), abiBlock);
  }

  if (!source.contains('-DANDROID_STL=c++_shared')) {
    final argsBlock = isKotlinDsl
        ? 'defaultConfig {\n        externalNativeBuild {\n'
            '            cmake { arguments += listOf("-DANDROID_STL=c++_shared") }\n'
            '        }'
        : 'defaultConfig {\n        externalNativeBuild {\n'
            '            cmake { arguments "-DANDROID_STL=c++_shared" }\n'
            '        }';
    source = source.replaceFirst(RegExp(r'defaultConfig\s*\{'), argsBlock);
  }

  if (!source.contains('path = file("src/main/cpp/CMakeLists.txt")') &&
      !source.contains('path file("src/main/cpp/CMakeLists.txt")')) {
    final cmakeBlock = isKotlinDsl
        ? '    externalNativeBuild {\n'
            '        cmake {\n'
            '            path = file("src/main/cpp/CMakeLists.txt")\n'
            '            version = "3.22.1"\n'
            '        }\n'
            '    }\n\n'
        : '    externalNativeBuild {\n'
            '        cmake {\n'
            '            path file("src/main/cpp/CMakeLists.txt")\n'
            '            version "3.22.1"\n'
            '        }\n'
            '    }\n\n';
    final buildTypesMarker = RegExp(r'^[ \t]*buildTypes[ \t]*\{', multiLine: true);
    if (!buildTypesMarker.hasMatch(source)) {
      throw const FormatException('Could not find the buildTypes block.');
    }
    source = source.replaceFirstMapped(
      buildTypesMarker,
      (match) => '$cmakeBlock${match.group(0)}',
    );
  }

  // Remove the old Sherpa AAR dependency if this project had the earlier
  // staged-only setup. The active bridge now links Cactus via CMake.
  source = source.replaceAll(
    RegExp(
      r"""^[ \t]*implementation[ \t]*(?:\([ \t]*)?files[ \t]*\([ \t]*['"]libs/sherpa-onnx-2\.0\.1\.aar['"][ \t]*\)[ \t]*\)?[ \t]*;?[ \t]*\n?""",
      multiLine: true,
    ),
    '',
  );

  return source;
}

void main() {
  final candidates = <File>[
    File('android/app/build.gradle.kts'),
    File('android/app/build.gradle'),
  ];
  final existing = candidates.where((file) => file.existsSync()).toList();
  if (existing.isEmpty) {
    stderr.writeln(
      'android/app/build.gradle(.kts) was not found. Run setup.ps1 first.',
    );
    exitCode = 1;
    return;
  }

  final file = existing.first;
  final isKotlinDsl = file.path.endsWith('.kts');
  try {
    final configured = configureAndroidGradle(
      file.readAsStringSync(),
      isKotlinDsl: isKotlinDsl,
    );
    file.writeAsStringSync(configured);
  } on FormatException catch (error) {
    stderr.writeln('Android Gradle configuration failed: ${error.message}');
    exitCode = 1;
    return;
  }

  stdout.writeln(
    'Android configured (${isKotlinDsl ? "Kotlin DSL" : "Groovy"}): '
    'stable app ID, Kotlin plugin, minSdk 24, ARM64 ABI and CMake 3.22.1.',
  );
}
