import 'package:flutter/material.dart';
import 'package:scrollable_positioned_list/scrollable_positioned_list.dart';

import '../app_services.dart';
import '../controllers/reader_controller.dart';
import '../core/document.dart';
import '../core/text/lang.dart';
import '../core/text/language_segmenter.dart';

/// Shows the document paragraph by paragraph, highlights the sentence and
/// word being read, keeps it in view, and starts reading where you tap.
class ReaderView extends StatefulWidget {
  const ReaderView({super.key});

  @override
  State<ReaderView> createState() => _ReaderViewState();
}

class _ReaderViewState extends State<ReaderView> {
  final _scroll = ItemScrollController();
  final _positions = ItemPositionsListener.create();
  int _lastParagraph = -1;
  ReaderController? _reader;

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    final r = AppScope.of(context).reader;
    if (r != _reader) {
      _reader?.removeListener(_follow);
      _reader = r..addListener(_follow);
    }
  }

  @override
  void dispose() {
    _reader?.removeListener(_follow);
    super.dispose();
  }

  /// Scrolls when the spoken paragraph leaves the visible area.
  void _follow() {
    final seg = _reader?.currentSegment;
    if (seg == null || seg.paragraph == _lastParagraph) return;
    _lastParagraph = seg.paragraph;
    if (!_scroll.isAttached) return;
    final visible = _positions.itemPositions.value
        .where((p) => p.itemLeadingEdge >= 0 && p.itemTrailingEdge <= 0.85)
        .map((p) => p.index)
        .toSet();
    if (!visible.contains(seg.paragraph)) {
      _scroll.scrollTo(index: seg.paragraph, duration: const Duration(milliseconds: 350), alignment: 0.2);
    }
  }

  @override
  Widget build(BuildContext context) {
    final s = AppScope.of(context);
    final reader = s.reader;
    final doc = reader.document!;
    final segsByParagraph = <int, List<int>>{};
    for (var i = 0; i < doc.segments.length; i++) {
      segsByParagraph.putIfAbsent(doc.segments[i].paragraph, () => []).add(i);
    }
    return Column(
      children: [
        _DocInfoBar(doc: doc),
        Expanded(
          child: ListenableBuilder(
            listenable: Listenable.merge([reader, s.settings]),
            builder: (context, _) => ScrollablePositionedList.builder(
              itemScrollController: _scroll,
              itemPositionsListener: _positions,
              initialScrollIndex: (reader.currentSegment?.paragraph ?? 0).clamp(0, doc.paragraphs.isEmpty ? 0 : doc.paragraphs.length - 1),
              initialAlignment: 0.1,
              padding: const EdgeInsets.fromLTRB(16, 8, 16, 24),
              itemCount: doc.paragraphs.length,
              itemBuilder: (context, i) => _Paragraph(
                index: i,
                text: doc.paragraphs[i],
                segments: [for (final k in segsByParagraph[i] ?? const <int>[]) doc.segments[k]],
                active: reader.currentSegment?.paragraph == i ? reader.currentSegment : null,
                word: reader.currentSegment?.paragraph == i ? reader.currentWord : null,
                fontSize: s.settings.fontSize,
                onTap: () => reader.playFromParagraph(i),
              ),
            ),
          ),
        ),
      ],
    );
  }
}

class _DocInfoBar extends StatelessWidget {
  const _DocInfoBar({required this.doc});
  final ReaderDocument doc;

  @override
  Widget build(BuildContext context) {
    final stats = doc.languageStats();
    final total = stats.values.fold<int>(0, (a, b) => a + b);
    final chips = <Widget>[
      for (final l in Lang.values)
        if ((stats[l] ?? 0) > 0)
          Chip(
            visualDensity: VisualDensity.compact,
            label: Text('${l.nativeName} ${(100 * (stats[l] ?? 0) / (total == 0 ? 1 : total)).round()}%'),
          ),
      Chip(visualDensity: VisualDensity.compact, label: Text(doc.format.toUpperCase())),
      if (doc.ocrPages.isNotEmpty)
        Chip(visualDensity: VisualDensity.compact, avatar: const Icon(Icons.document_scanner, size: 16), label: Text('OCR ${doc.ocrPages.length}p')),
    ];
    return Padding(
      padding: const EdgeInsets.fromLTRB(12, 6, 12, 0),
      child: Wrap(spacing: 6, runSpacing: 4, children: chips),
    );
  }
}

class _Paragraph extends StatelessWidget {
  const _Paragraph({
    required this.index,
    required this.text,
    required this.segments,
    required this.active,
    required this.word,
    required this.fontSize,
    required this.onTap,
  });

  final int index;
  final String text;
  final List<TextSegment> segments;
  final TextSegment? active;
  final (int, int)? word;
  final double fontSize;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    final scheme = Theme.of(context).colorScheme;
    final first = LanguageSegmenter.firstStrongLang(text);
    final rtl = first == Lang.ar;
    final base = TextStyle(fontSize: fontSize, height: 1.7, color: scheme.onSurface);
    final spans = <TextSpan>[];

    if (active == null) {
      spans.add(TextSpan(text: text, style: base));
    } else {
      final a = active!;
      final sentenceStyle = base.copyWith(backgroundColor: scheme.primaryContainer.withValues(alpha: 0.55));
      final wordStyle = base.copyWith(
        backgroundColor: scheme.tertiaryContainer,
        color: scheme.onTertiaryContainer,
        fontWeight: FontWeight.w600,
      );
      // Cut points: sentence bounds and (if inside it) word bounds.
      final w = word;
      final cuts = <int>{0, a.start, a.end, text.length};
      if (w != null && w.$1 >= a.start && w.$2 <= a.end && w.$1 < w.$2) {
        cuts..add(w.$1)..add(w.$2);
      }
      final sorted = cuts.where((c) => c >= 0 && c <= text.length).toList()..sort();
      for (var k = 0; k + 1 < sorted.length; k++) {
        final s = sorted[k], e = sorted[k + 1];
        if (s == e) continue;
        TextStyle style = base;
        if (s >= a.start && e <= a.end) {
          style = (w != null && s >= w.$1 && e <= w.$2) ? wordStyle : sentenceStyle;
        }
        spans.add(TextSpan(text: text.substring(s, e), style: style));
      }
    }

    return InkWell(
      onTap: onTap,
      borderRadius: BorderRadius.circular(8),
      child: Padding(
        padding: const EdgeInsets.symmetric(vertical: 6, horizontal: 4),
        child: Text.rich(
          TextSpan(children: spans),
          textDirection: rtl ? TextDirection.rtl : TextDirection.ltr,
          textAlign: TextAlign.start,
        ),
      ),
    );
  }
}
