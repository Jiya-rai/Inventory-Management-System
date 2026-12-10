import 'dart:io';

import 'package:flutter/foundation.dart';
import 'package:flutter/services.dart';
import 'package:path/path.dart' as p;
import 'package:path_provider/path_provider.dart';
import 'package:permission_handler/permission_handler.dart';

import 'speech_provider.dart';

/// Shruti Hindi running locally through the Cactus 4.1.0 Android JNI bridge.
/// The model is copied to app-private storage; audio is not sent to a server.
class ShrutiSpeechProvider implements SpeechRecognitionProvider {
  ShrutiSpeechProvider();

  static const MethodChannel _channel = MethodChannel('com.nonentity/voice');
  static const int _minModelBytes = 1000000;

  bool _loaded = false;

  @override
  String get name => 'Shruti Hindi (offline)';

  Future<String> modelPath() async {
    final directory = await getApplicationSupportDirectory();
    return p.join(directory.path, 'models', 'shruti.cact');
  }

  Future<bool> modelInstalled() async {
    try {
      final file = File(await modelPath());
      return await file.exists() && await file.length() > _minModelBytes;
    } on FileSystemException {
      return false;
    }
  }

  /// Copies assets/models/shruti.cact to app-private storage without leaving a
  /// partially written model if the app is interrupted during installation.
  Future<bool> installFromAssets() async {
    try {
      final data = await rootBundle.load('assets/models/shruti.cact');
      final destination = File(await modelPath());
      await destination.parent.create(recursive: true);
      final temporary = File('${destination.path}.installing');
      await temporary.writeAsBytes(
        data.buffer.asUint8List(data.offsetInBytes, data.lengthInBytes),
        flush: true,
      );
      if (await temporary.length() <= _minModelBytes) {
        await temporary.delete();
        return false;
      }
      if (await destination.exists()) await destination.delete();
      await temporary.rename(destination.path);
      return await modelInstalled();
    } on FlutterError {
      return false;
    } on FileSystemException {
      return false;
    }
  }

  /// Imports a model selected by the user. Cactus keeps one process-global
  /// model and has no unload API, so replacing an already loaded model requires
  /// restarting the app first.
  Future<void> importModel(File source) async {
    final native = await _native();
    if (native['loaded'] == true || _loaded) {
      throw SpeechException(
        'MODEL_ALREADY_LOADED',
        'The current model is already loaded. Restart the app before replacing it.',
      );
    }
    final length = await source.length();
    if (length <= _minModelBytes) {
      throw SpeechException('BAD_MODEL', 'This file is too small to be a Shruti model');
    }
    final destination = File(await modelPath());
    await destination.parent.create(recursive: true);
    final temporary = File('${destination.path}.importing');
    try {
      await source.copy(temporary.path);
      if (await temporary.length() != length) {
        throw SpeechException('COPY_FAILED', 'The model file was not copied completely');
      }
      if (await destination.exists()) await destination.delete();
      await temporary.rename(destination.path);
      _loaded = false;
    } finally {
      if (await temporary.exists()) await temporary.delete();
    }
  }

  Future<Map<String, dynamic>> _native() async {
    try {
      return await _channel.invokeMapMethod<String, dynamic>('status') ?? const {};
    } on MissingPluginException {
      return const {'linked': false, 'unsupported': true};
    } on PlatformException catch (error) {
      return {'linked': false, 'error': error.message};
    }
  }

  @override
  Future<SpeechStatus> status() async {
    final native = await _native();
    if (native['linked'] != true) return SpeechStatus.engineMissing;

    final permission = await Permission.microphone.status;
    if (permission.isPermanentlyDenied) return SpeechStatus.permissionDenied;

    if (!await modelInstalled() && !await installFromAssets()) {
      return SpeechStatus.modelMissing;
    }

    try {
      await prepare(); // The mic stays disabled until the native model is loaded.
      return SpeechStatus.ready;
    } on SpeechException catch (error) {
      if (error.code == 'ENGINE_MISSING') return SpeechStatus.engineMissing;
      if (error.code == 'MODEL_MISSING') return SpeechStatus.modelMissing;
      return SpeechStatus.error;
    } catch (_) {
      return SpeechStatus.error;
    }
  }

  @override
  Future<void> prepare() async {
    final native = await _native();
    if (native['linked'] != true) {
      throw SpeechException(
        'ENGINE_MISSING',
        'The Cactus 4.1.0 Android engine is not linked. Run the setup script and rebuild the app.',
      );
    }
    if (native['loaded'] == true) {
      _loaded = true;
      return;
    }
    if (!await modelInstalled() && !await installFromAssets()) {
      throw SpeechException(
        'MODEL_MISSING',
        'shruti.cact is not installed. Run the model setup script or import it in Settings > Voice.',
      );
    }

    final result = await _channel.invokeMapMethod<String, dynamic>('load', {
      'path': await modelPath(),
    });
    if (result == null || result['ok'] != true) {
      _loaded = false;
      throw SpeechException(
        'LOAD_FAILED',
        (result?['error'] as String?) ?? 'Could not load the Shruti model',
      );
    }
    _loaded = true;
  }

  @override
  Future<void> startListening() async {
    final permission = await Permission.microphone.request();
    if (!permission.isGranted) {
      throw SpeechException('NO_PERMISSION', 'Microphone permission is needed for voice entry');
    }
    await prepare();
    final result = await _channel.invokeMapMethod<String, dynamic>('start');
    if (result == null || result['ok'] != true) {
      throw SpeechException(
        'START_FAILED',
        (result?['error'] as String?) ?? 'Could not start microphone recording',
      );
    }
  }

  @override
  Future<ListeningLevel> level() async {
    final result = await _channel.invokeMapMethod<String, dynamic>('level') ?? const {};
    return ListeningLevel(
      recording: result['recording'] == true,
      rms: ((result['rms'] as num?) ?? 0).toDouble(),
      speechDetected: result['speech'] == true,
      silenceMs: (result['silenceMs'] as num?)?.toInt() ?? 0,
      elapsedMs: (result['elapsedMs'] as num?)?.toInt() ?? 0,
      full: result['full'] == true,
      error: result['error'] as String?,
    );
  }

  @override
  Future<SpeechResult> stopAndTranscribe({
    List<String> keywords = const [],
    bool retainAudio = false,
  }) async {
    await _channel.invokeMapMethod<String, dynamic>('stop');
    final result = await _channel.invokeMapMethod<String, dynamic>('transcribe', {
      'keywords': keywords.isEmpty ? null : keywords.join(','),
      'language': null, // Keep automatic Hindi/Hinglish/English detection.
      'retain': retainAudio,
    });
    if (result == null || result['ok'] != true) {
      throw SpeechException(
        'TRANSCRIBE_FAILED',
        (result?['error'] as String?) ?? 'Could not understand the audio',
      );
    }
    return SpeechResult(
      text: ((result['text'] as String?) ?? '').trim(),
      language: result['language'] as String?,
      latencyMs: (result['latencyMs'] as num?)?.toInt() ?? 0,
      audioSeconds: ((result['audioSeconds'] as num?) ?? 0).toDouble(),
      pssKb: (result['pssKb'] as num?)?.toInt(),
      raw: (result['raw'] as String?) ?? '',
    );
  }

  @override
  Future<void> cancel() async {
    try {
      await _channel.invokeMethod<void>('cancel');
    } on MissingPluginException {
      // The Android bridge is not available on non-Android platforms.
    } on PlatformException {
      // The app is already shutting down or the activity is being recreated.
    }
  }

  Future<int> savedAudioCount() async {
    try {
      return await _channel.invokeMethod<int>('audioCount') ?? 0;
    } on MissingPluginException {
      return 0;
    }
  }

  Future<int> clearSavedAudio() async {
    try {
      return await _channel.invokeMethod<int>('clearAudio') ?? 0;
    } on MissingPluginException {
      return 0;
    }
  }

  Future<File> benchmarkFile() async {
    final directory = await getApplicationSupportDirectory();
    return File(p.join(directory.path, 'voice_benchmark.csv'));
  }

  Future<void> logBenchmark(SpeechResult result) async {
    final file = await benchmarkFile();
    if (await file.exists()) {
      final lines = await file.readAsLines();
      final firstLine = lines.isEmpty ? '' : lines.first;
      if (firstLine.toLowerCase().contains('transcript')) {
        // Earlier builds stored recognised speech in this diagnostic CSV.
        // Remove that legacy file instead of carrying private voice content forward.
        await file.delete();
      }
    }
    if (!await file.exists()) {
      await file.writeAsString('timestamp,audio_seconds,latency_ms,pss_kb\n');
    }
    await file.writeAsString(
      '${DateTime.now().toIso8601String()},${result.audioSeconds.toStringAsFixed(2)},'
      '${result.latencyMs},${result.pssKb ?? ''}\n',
      mode: FileMode.append,
    );
  }
}
