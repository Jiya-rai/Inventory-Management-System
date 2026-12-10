// Scores speech-recognition output.
//
//   dart run tool/wer_cli.dart results.tsv
//
// results.tsv: one clip per line, tab separated:  <what was really said> TAB <what Shruti returned>
// Prints the word error rate per clip and for the whole file.
import 'dart:io';

import 'package:nonentity/voice/nlp/wer.dart';

void main(List<String> args) {
  if (args.isEmpty) {
    stderr.writeln('usage: dart run tool/wer_cli.dart results.tsv');
    exit(64);
  }
  final refs = <String>[];
  final hyps = <String>[];
  for (final line in File(args.first).readAsLinesSync()) {
    if (line.trim().isEmpty || line.startsWith('#')) continue;
    final parts = line.split('\t');
    if (parts.length < 2) continue;
    refs.add(parts[0]);
    hyps.add(parts[1]);
  }
  for (var i = 0; i < refs.length; i++) {
    final w = Wer.rate(refs[i], hyps[i]);
    stdout.writeln('${(w * 100).toStringAsFixed(0).padLeft(4)}%  ${refs[i]}  =>  ${hyps[i]}');
  }
  stdout.writeln('\nclips: ${refs.length}   corpus WER: ${(Wer.corpus(refs, hyps) * 100).toStringAsFixed(1)}%');
}
