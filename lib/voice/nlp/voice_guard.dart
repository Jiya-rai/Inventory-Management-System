import 'command_parser.dart';

/// Detects the same voice sentence being saved twice within a short time
/// (e.g. the shopkeeper repeats the command because the screen was slow).
class VoiceGuard {
  VoiceGuard._();

  static String? _last;
  static DateTime? _at;
  static const Duration window = Duration(seconds: 90);

  static String _key(String transcript) => Tokenizer.tokens(transcript).join(' ');

  static void remember(String transcript, {DateTime? now}) {
    _last = _key(transcript);
    _at = now ?? DateTime.now();
  }

  static bool isDuplicate(String transcript, {DateTime? now}) {
    if (_last == null || _at == null) return false;
    final t = now ?? DateTime.now();
    return _key(transcript) == _last && t.difference(_at!) < window;
  }

  static void reset() {
    _last = null;
    _at = null;
  }
}
