/// Word error rate = (substitutions + deletions + insertions) / reference words.
class Wer {
  const Wer._();

  static List<String> _words(String s) => s
      .toLowerCase()
      .replaceAll(RegExp(r'[.,!?;:"()।]'), ' ')
      .split(RegExp(r'\s+'))
      .where((w) => w.isNotEmpty)
      .toList();

  static double rate(String reference, String hypothesis) {
    final r = _words(reference);
    final h = _words(hypothesis);
    if (r.isEmpty) return h.isEmpty ? 0 : 1;
    final d = List.generate(r.length + 1, (_) => List<int>.filled(h.length + 1, 0));
    for (var i = 0; i <= r.length; i++) {
      d[i][0] = i;
    }
    for (var j = 0; j <= h.length; j++) {
      d[0][j] = j;
    }
    for (var i = 1; i <= r.length; i++) {
      for (var j = 1; j <= h.length; j++) {
        final cost = r[i - 1] == h[j - 1] ? 0 : 1;
        var best = d[i - 1][j - 1] + cost;
        if (d[i - 1][j] + 1 < best) best = d[i - 1][j] + 1;
        if (d[i][j - 1] + 1 < best) best = d[i][j - 1] + 1;
        d[i][j] = best;
      }
    }
    return d[r.length][h.length] / r.length;
  }

  /// Corpus WER: total edit distance / total reference words.
  static double corpus(List<String> refs, List<String> hyps) {
    var errors = 0.0;
    var words = 0;
    for (var i = 0; i < refs.length; i++) {
      final n = _words(refs[i]).length;
      errors += rate(refs[i], hyps[i]) * n;
      words += n;
    }
    return words == 0 ? 0 : errors / words;
  }
}
