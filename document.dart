import 'text/lang.dart';
import 'text/language_segmenter.dart';

/// Where a paragraph came from inside a PDF: its page and, for every UTF-16
/// unit of the paragraph, the index of the matching character in the page's
/// raw text (PDFium `loadText().fullText`). [charIndex] is empty for OCR'd
/// pages, which have no character positions.
class PdfTextSource {
  const PdfTextSource(this.page, this.charIndex);
  final int page;
  final List<int> charIndex;

  bool get hasPositions => charIndex.isNotEmpty;
}

/// A loaded document: plain paragraphs plus the speech segments built from them.
class ReaderDocument {
  ReaderDocument({
    required this.title,
    required List<String> paragraphs,
    this.sourcePath,
    this.format = 'txt',
    this.ocrPages = const [],
    this.scannedPages = const [],
    this.pdfSources = const [],
  }) : paragraphs = pdfSources.isEmpty ? _clean(paragraphs) : List.unmodifiable(paragraphs) {
    assert(pdfSources.isEmpty || pdfSources.length == paragraphs.length);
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

  /// One entry per paragraph for PDFs (empty for other formats).
  final List<PdfTextSource> pdfSources;

  bool get hasPdfLayout => format == 'pdf' && sourcePath != null && pdfSources.isNotEmpty;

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

  /// Segment covering [offset] in [paragraph] (or the nearest one after it).
  int segmentAt(int paragraph, int offset) {
    final first = segmentForParagraph(paragraph);
    if (first < 0) return -1;
    var best = first;
    for (var i = first; i < segments.length && segments[i].paragraph == paragraph; i++) {
      best = i;
      if (offset < segments[i].end) break;
    }
    return best;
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
