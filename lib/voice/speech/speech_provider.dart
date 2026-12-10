enum SpeechStatus { ready, modelMissing, engineMissing, permissionDenied, error }

class SpeechResult {
  const SpeechResult({
    required this.text,
    required this.latencyMs,
    required this.audioSeconds,
    this.language,
    this.pssKb,
    this.raw = '',
  });

  final String text;
  final String? language;

  /// Time spent inside the speech engine only (not recording).
  final int latencyMs;
  final double audioSeconds;

  /// Process memory (PSS) right after transcription, for benchmarking peak RAM.
  final int? pssKb;
  final String raw;
}

class ListeningLevel {
  const ListeningLevel({
    required this.recording,
    required this.rms,
    required this.speechDetected,
    required this.silenceMs,
    required this.elapsedMs,
    required this.full,
    this.error,
  });

  final bool recording;
  final double rms;
  final bool speechDetected;
  final int silenceMs;
  final int elapsedMs;
  final bool full;
  final String? error;
}

class SpeechException implements Exception {
  SpeechException(this.code, this.message);
  final String code;
  final String message;
  @override
  String toString() => message;
}

/// Swappable speech engine. The only implementation shipped is [ShrutiSpeechProvider].
/// A provider only produces TEXT. It never touches stock, bills or the database.
abstract class SpeechRecognitionProvider {
  String get name;
  Future<SpeechStatus> status();

  /// Loads the model once (no-op when already loaded).
  Future<void> prepare();

  Future<void> startListening();
  Future<ListeningLevel> level();
  Future<SpeechResult> stopAndTranscribe({List<String> keywords = const [], bool retainAudio = false});
  Future<void> cancel();
}
