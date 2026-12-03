import 'lang.dart';
import 'language_segmenter.dart';

class WordEstimator {
  /// Estimates the spoken word from playback progress for engines that do
  /// not report word timings (online REST engines, SAPI voices).
  static (int, int)? estimate(SpeechText s, double fraction) {
    final t = s.text;
    if (t.isEmpty) return null;
    // Engines add ~150 ms silence at both ends; compress progress a little.
    final f = ((fraction - 0.04) / 0.92).clamp(0.0, 1.0);
    // Weight: letters 1, spaces 1, punctuation 4 (pauses).
    final weights = List<double>.filled(t.length, 1);
    var total = 0.0;
    for (var i = 0; i < t.length; i++) {
      final c = t.codeUnitAt(i);
      if (c == 0x2C || c == 0x2E || c == 0x3B || c == 0x3A || c == 0x060C || c == 0x0964 || c == 0x061F) {
        weights[i] = 4;
      }
      total += weights[i];
    }
    var target = f * total, acc = 0.0, idx = 0;
    for (; idx < t.length; idx++) {
      acc += weights[idx];
      if (acc >= target) break;
    }
    idx = idx.clamp(0, t.length - 1);
    var a = idx, b = idx;
    while (a > 0 && t.codeUnitAt(a - 1) != 0x20) {
      a--;
    }
    while (b < t.length && t.codeUnitAt(b) != 0x20) {
      b++;
    }
    return (s.toSource(a), s.toSource(b - 1) + 1);
  }


  static (int, int)? estimateWord(String text, Lang lang, double fraction) =>
      estimate(SpeechText.build(text, lang), fraction);
}
