import 'text/lang.dart';
import 'text/language_segmenter.dart';

/// A loaded document: plain paragraphs plus the speech segments built from them.
class ReaderDocument {
  ReaderDocument({
    required this.title,
    required List<String> paragraphs,
    this.sourcePath,
    this.format = 'txt',
    this.ocrPages = const [],
    this.scannedPages = const [],
  }) : paragraphs = _clean(paragraphs) {
    segments = LanguageSegmenter().segmentDocument(this.paragraphs);
    _firstSegmentOfParagraph = List<int>.filled(this.paragraphs.length, -1);
    for (var i = segments.length - 1; i >= 0; i--) {
      _firstSegmentOfParagraph[segments[i].paragraph] = i;
    }
  }

  final String title;
  final List<String> paragraphs;
  final String? sourcePath;
  final String format;

  /// PDF pages (1-based) whose text came from OCR.
  final List<int> ocrPages;

  /// PDF pages (1-based) that look scanned (no text layer) and were not OCR'd.
  final List<int> scannedPages;

  late final List<TextSegment> segments;
  late final List<int> _firstSegmentOfParagraph;

  bool get isEmpty => segments.isEmpty;

  int get characterCount => paragraphs.fold(0, (a, p) => a + p.length);

  /// Index of the first segment at or after [paragraph], or -1.
  int segmentForParagraph(int paragraph) {
    for (var p = paragraph; p < paragraphs.length; p++) {
      final s = _firstSegmentOfParagraph[p];
      if (s >= 0) return s;
    }
    return -1;
  }

  /// Which languages occur and how many characters each has.
  Map<Lang, int> languageStats() {
    final m = <Lang, int>{};
    for (final s in segments) {
      m[s.lang] = (m[s.lang] ?? 0) + s.text.length;
    }
    return m;
  }

  static List<String> _clean(List<String> input) {
    final out = <String>[];
    for (final raw in input) {
      final p = raw
          .replaceAll('\r\n', '\n')
          .replaceAll('\r', '\n')
          .replaceAll(RegExp(r'[ \t ]+'), ' ')
          .replaceAll(RegExp(r' *\n *'), '\n')
          .trim();
      if (p.isNotEmpty) out.add(p);
    }
    return out;
  }
}
