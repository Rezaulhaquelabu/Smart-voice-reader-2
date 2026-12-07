import 'lang.dart';

/// Script class of a single code point.
enum ScriptClass { bengali, arabic, latin, neutral }

/// A piece of a paragraph that is read with one voice.
///
/// [start] and [end] are UTF-16 offsets into the paragraph string, so the
/// UI can highlight exactly the characters being spoken. The original text
/// is never modified: Arabic harakat, RTL marks and punctuation stay intact.
class TextSegment {
  TextSegment({
    required this.paragraph,
    required this.start,
    required this.end,
    required this.lang,
    required this.text,
  });

  final int paragraph;
  final int start;
  final int end;
  final Lang lang;
  final String text;

  @override
  String toString() => 'Seg(p$paragraph $start-$end ${lang.code}: "$text")';
}

class LanguageSegmenter {
  LanguageSegmenter({this.maxChunkLength = 350, this.minLatinRun = 2});

  /// Long sentences are split near this length so every engine accepts them
  /// and highlighting moves often enough.
  final int maxChunkLength;

  /// Latin runs shorter than this many letters (e.g. a lone "A") inside
  /// Bengali/Arabic text are read by the surrounding voice.
  final int minLatinRun;

  static ScriptClass classify(int cp) {
    if (cp >= 0x0980 && cp <= 0x09FF) return ScriptClass.bengali;
    if ((cp >= 0x0600 && cp <= 0x06FF) ||
        (cp >= 0x0750 && cp <= 0x077F) ||
        (cp >= 0x0870 && cp <= 0x08FF) ||
        (cp >= 0xFB50 && cp <= 0xFDFF) ||
        (cp >= 0xFE70 && cp <= 0xFEFF)) {
      // Arabic punctuation (، ؛ ؟) and Arabic-Indic digits stay neutral so
      // they attach to the surrounding run instead of forcing a switch.
      if (cp == 0x060C || cp == 0x061B || cp == 0x061F || cp == 0x06D4) {
        return ScriptClass.neutral;
      }
      if (cp >= 0x0660 && cp <= 0x0669) return ScriptClass.neutral;
      if (cp >= 0x06F0 && cp <= 0x06F9) return ScriptClass.neutral;
      return ScriptClass.arabic;
    }
    if ((cp >= 0x41 && cp <= 0x5A) ||
        (cp >= 0x61 && cp <= 0x7A) ||
        (cp >= 0xC0 && cp <= 0x24F && cp != 0xD7 && cp != 0xF7)) {
      return ScriptClass.latin;
    }
    return ScriptClass.neutral;
  }

  static Lang? _langOf(ScriptClass c) => switch (c) {
        ScriptClass.bengali => Lang.bn,
        ScriptClass.arabic => Lang.ar,
        ScriptClass.latin => Lang.en,
        ScriptClass.neutral => null,
      };

  /// Language of the first strong character, used for paragraph direction.
  static Lang? firstStrongLang(String text) {
    for (final r in text.runes) {
      final l = _langOf(classify(r));
      if (l != null) return l;
    }
    return null;
  }

  /// Most frequent language in [text] (by strong characters).
  static Lang dominantLang(String text, {Lang fallback = Lang.en}) {
    final counts = <Lang, int>{};
    for (final r in text.runes) {
      final l = _langOf(classify(r));
      if (l != null) counts[l] = (counts[l] ?? 0) + 1;
    }
    if (counts.isEmpty) return fallback;
    return counts.entries.reduce((a, b) => a.value >= b.value ? a : b).key;
  }

  /// Splits every paragraph into language runs, then into readable chunks.
  List<TextSegment> segmentDocument(List<String> paragraphs) {
    final out = <TextSegment>[];
    Lang last = dominantLang(paragraphs.take(50).join('\n'));
    for (var p = 0; p < paragraphs.length; p++) {
      final segs = segmentParagraph(p, paragraphs[p], inherit: last);
      if (segs.isNotEmpty) last = segs.last.lang;
      out.addAll(segs);
    }
    return out;
  }

  List<TextSegment> segmentParagraph(int index, String text,
      {Lang inherit = Lang.en}) {
    final runs = _languageRuns(text, inherit);
    final out = <TextSegment>[];
    for (final run in runs) {
      for (final (s, e) in _chunks(text, run.$1, run.$2)) {
        final trimmed = _trim(text, s, e);
        if (trimmed == null) continue;
        final t = text.substring(trimmed.$1, trimmed.$2);
        if (!_hasSpeakable(t)) continue;
        out.add(TextSegment(
            paragraph: index,
            start: trimmed.$1,
            end: trimmed.$2,
            lang: run.$3,
            text: t));
      }
    }
    return out;
  }

  /// Returns (start, end, lang) runs covering the whole paragraph.
  List<(int, int, Lang)> _languageRuns(String text, Lang inherit) {
    // Per UTF-16 index classification (surrogate pairs share the class).
    final n = text.length;
    final cls = List<ScriptClass>.filled(n, ScriptClass.neutral);
    var i = 0;
    for (final r in text.runes) {
      final c = classify(r);
      final w = r > 0xFFFF ? 2 : 1;
      for (var k = 0; k < w; k++) {
        cls[i + k] = c;
      }
      i += w;
    }

    // Demote very short Latin words inside non-Latin text to neutral.
    if (minLatinRun > 1) {
      var j = 0;
      while (j < n) {
        if (cls[j] == ScriptClass.latin) {
          var k = j;
          while (k < n && cls[k] == ScriptClass.latin) {
            k++;
          }
          if (k - j < minLatinRun && _surroundedByOtherScript(cls, j, k)) {
            for (var m = j; m < k; m++) {
              cls[m] = ScriptClass.neutral;
            }
          }
          j = k;
        } else {
          j++;
        }
      }
    }

    final runs = <(int, int, Lang)>[];
    Lang? current;
    var runStart = 0;
    var lastStrongEnd = 0;
    for (var j = 0; j < n; j++) {
      final l = _langOf(cls[j]);
      if (l == null) continue;
      if (current == null) {
        current = l;
      } else if (l != current) {
        // Split after the last strong char plus trailing closing punctuation.
        var split = lastStrongEnd;
        while (split < j && _isClosingPunct(text.codeUnitAt(split))) {
          split++;
        }
        runs.add((runStart, split, current));
        runStart = split;
        current = l;
      }
      lastStrongEnd = j + 1;
    }
    runs.add((runStart, n, current ?? inherit));
    return runs;
  }

  bool _surroundedByOtherScript(List<ScriptClass> cls, int s, int e) {
    ScriptClass? before;
    for (var k = s - 1; k >= 0; k--) {
      if (cls[k] != ScriptClass.neutral) {
        before = cls[k];
        break;
      }
    }
    ScriptClass? after;
    for (var k = e; k < cls.length; k++) {
      if (cls[k] != ScriptClass.neutral) {
        after = cls[k];
        break;
      }
    }
    final other = before ?? after;
    if (other == null || other == ScriptClass.latin) return false;
    return (before == null || before == other) &&
        (after == null || after == other);
  }

  static bool _isClosingPunct(int c) =>
      c == 0x2E || // .
      c == 0x2C || // ,
      c == 0x21 || // !
      c == 0x3F || // ?
      c == 0x3A || // :
      c == 0x3B || // ;
      c == 0x29 || // )
      c == 0x5D || // ]
      c == 0x7D || // }
      c == 0x22 || // "
      c == 0x27 || // '
      c == 0x2019 ||
      c == 0x201D ||
      c == 0x0964 || // ।
      c == 0x0965 || // ॥
      c == 0x060C || // ،
      c == 0x061B || // ؛
      c == 0x061F || // ؟
      c == 0x06D4; // ۔

  static bool _isSentenceEnd(String text, int i) {
    final c = text.codeUnitAt(i);
    if (c == 0x0A || c == 0x0964 || c == 0x0965 || c == 0x061F || c == 0x06D4) {
      return true;
    }
    if (c == 0x21 || c == 0x3F) return true;
    if (c == 0x2E) {
      // "3.14" or "e.g" are not sentence ends.
      if (i + 1 >= text.length) return true;
      final next = text.codeUnitAt(i + 1);
      final spaced = next == 0x20 || next == 0x0A || next == 0x09 || next == 0x22 ||
          next == 0x201D || next == 0x29;
      return spaced && !_isAbbreviation(text, i);
    }
    return false;
  }

  static const _abbreviations = {
    'mr', 'mrs', 'ms', 'dr', 'prof', 'st', 'jr', 'sr', 'vs', 'etc', 'e.g', //
    'i.e', 'no', 'fig', 'vol', 'pp', 'p', 'mt', 'gen', 'col', 'lt', 'sgt',
    'inc', 'ltd', 'co', 'approx', 'dept', 'univ', 'md', 'u.s', 'a.m', 'p.m',
  };

  /// True when the '.' at [dot] ends an abbreviation like "Dr." or an initial.
  static bool _isAbbreviation(String text, int dot) {
    var s = dot;
    while (s > 0) {
      final c = text.codeUnitAt(s - 1);
      final isWordChar = (c >= 0x41 && c <= 0x5A) || (c >= 0x61 && c <= 0x7A) || c == 0x2E;
      if (!isWordChar) break;
      s--;
    }
    final word = text.substring(s, dot);
    if (word.isEmpty) return false;
    if (word.length == 1 && word.codeUnitAt(0) >= 0x41 && word.codeUnitAt(0) <= 0x5A) {
      return true; // initial, e.g. "A. Rahman"
    }
    return _abbreviations.contains(word.toLowerCase());
  }

  /// Sentence chunks inside [s, e), each at most [maxChunkLength] long.
  Iterable<(int, int)> _chunks(String text, int s, int e) sync* {
    var start = s;
    var i = s;
    while (i < e) {
      if (_isSentenceEnd(text, i)) {
        var end = i + 1;
        while (end < e && _isClosingPunct(text.codeUnitAt(end))) {
          end++;
        }
        yield* _limit(text, start, end);
        start = end;
        i = end;
        continue;
      }
      i++;
    }
    if (start < e) yield* _limit(text, start, e);
  }

  Iterable<(int, int)> _limit(String text, int s, int e) sync* {
    var start = s;
    while (e - start > maxChunkLength) {
      var cut = -1;
      // Prefer a comma-like break, then a space.
      for (var k = start + maxChunkLength; k > start + maxChunkLength ~/ 2; k--) {
        final c = text.codeUnitAt(k);
        if (c == 0x2C || c == 0x060C || c == 0x3B || c == 0x061B) {
          cut = k + 1;
          break;
        }
      }
      if (cut < 0) {
        for (var k = start + maxChunkLength; k > start; k--) {
          if (text.codeUnitAt(k) == 0x20) {
            cut = k + 1;
            break;
          }
        }
      }
      if (cut < 0) cut = start + maxChunkLength;
      // Never cut a surrogate pair in half.
      if (cut < text.length && _isLowSurrogate(text.codeUnitAt(cut))) cut++;
      yield (start, cut);
      start = cut;
    }
    if (start < e) yield (start, e);
  }

  static bool _isLowSurrogate(int c) => c >= 0xDC00 && c <= 0xDFFF;

  static (int, int)? _trim(String text, int s, int e) {
    while (s < e && _isSpace(text.codeUnitAt(s))) {
      s++;
    }
    while (e > s && _isSpace(text.codeUnitAt(e - 1))) {
      e--;
    }
    return s < e ? (s, e) : null;
  }

  static bool _isSpace(int c) =>
      c == 0x20 || c == 0x09 || c == 0x0A || c == 0x0D || c == 0xA0 ||
      c == 0x200E || c == 0x200F || c == 0xFEFF;

  static bool _hasSpeakable(String t) {
    for (final r in t.runes) {
      if (classify(r) != ScriptClass.neutral) return true;
      if ((r >= 0x30 && r <= 0x39) ||
          (r >= 0x0660 && r <= 0x0669) ||
          (r >= 0x06F0 && r <= 0x06F9) ||
          (r >= 0x09E6 && r <= 0x09EF)) {
        return true;
      }
    }
    return false;
  }
}

/// Text sent to a speech engine plus a map back to the displayed text.
///
/// Display text is never changed; this only affects what the engine
/// receives. [sourceIndex] maps every UTF-16 index of [text] to the index in
/// the original segment, so word timings reported by an engine can be
/// highlighted at the right place.
class SpeechText {
  SpeechText._(this.text, this.sourceIndex);

  final String text;
  final List<int> sourceIndex;

  static String prepare(String text, Lang lang) => build(text, lang).text;

  static SpeechText build(String source, Lang lang) {
    final sb = StringBuffer();
    final map = <int>[];
    var lastWasSpace = true; // trims leading whitespace
    for (var i = 0; i < source.length; i++) {
      final c = source.codeUnitAt(i);
      // Soft hyphen and bidi control marks are dropped.
      if (c == 0xAD || c == 0x200E || c == 0x200F ||
          (c >= 0x202A && c <= 0x202E) || (c >= 0x2066 && c <= 0x2069)) {
        continue;
      }
      // Tatweel (kashida) is purely visual; harakat are kept untouched.
      if (lang == Lang.ar && c == 0x0640) continue;
      final isSpace = c == 0x20 || c == 0x09 || c == 0x0A || c == 0x0D || c == 0xA0;
      if (isSpace) {
        if (lastWasSpace) continue;
        sb.writeCharCode(0x20);
        map.add(i);
        lastWasSpace = true;
        continue;
      }
      sb.writeCharCode(c);
      map.add(i);
      lastWasSpace = false;
    }
    var t = sb.toString();
    if (t.endsWith(' ')) {
      t = t.substring(0, t.length - 1);
      map.removeLast();
    }
    return SpeechText._(t, map);
  }

  /// Maps an index in [text] back to the original segment text.
  int toSource(int i) {
    if (sourceIndex.isEmpty) return 0;
    if (i <= 0) return sourceIndex.first;
    if (i >= sourceIndex.length) return sourceIndex.last + 1;
    return sourceIndex[i];
  }
}
