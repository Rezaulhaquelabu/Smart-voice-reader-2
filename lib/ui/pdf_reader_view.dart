import 'dart:ui' as ui;

import 'package:flutter/material.dart';
import 'package:pdfrx/pdfrx.dart';

import '../app_services.dart';
import '../controllers/reader_controller.dart';
import '../core/document.dart';

/// Shows the original PDF pages while reading. The sentence (and word)
/// being spoken is highlighted on the page itself, pages follow the
/// reading position, and tapping a line starts reading from there.
class PdfReaderView extends StatefulWidget {
  const PdfReaderView({super.key});

  @override
  State<PdfReaderView> createState() => _PdfReaderViewState();
}

class _PdfReaderViewState extends State<PdfReaderView> {
  final _ctl = PdfViewerController();
  final _texts = <int, PdfPageRawText?>{};
  final _loading = <int>{};
  ReaderController? _reader;
  ReaderDocument? _doc;
  int _lastIndex = -1;
  (int, int)? _lastWord;
  bool _ready = false;

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    final r = AppScope.of(context).reader;
    if (r != _reader) {
      _reader?.removeListener(_onReader);
      _reader = r..addListener(_onReader);
    }
  }

  @override
  void dispose() {
    _reader?.removeListener(_onReader);
    super.dispose();
  }

  PdfTextSource? _sourceOf(int paragraph) {
    final d = _doc;
    if (d == null || paragraph < 0 || paragraph >= d.pdfSources.length) return null;
    return d.pdfSources[paragraph];
  }

  void _onReader() {
    final r = _reader!;
    final seg = r.currentSegment;
    if (!_ready || !mounted) return;
    final indexChanged = r.currentIndex != _lastIndex;
    if (!indexChanged && r.currentWord == _lastWord) return;
    _lastWord = r.currentWord;
    _ctl.invalidate();
    if (!indexChanged || seg == null) return;
    _lastIndex = r.currentIndex;
    if (r.state == PlaybackState.playing || r.state == PlaybackState.loading) {
      _follow(seg.paragraph, seg.start, seg.end);
    }
  }

  /// Keeps the spoken sentence on screen.
  Future<void> _follow(int paragraph, int start, int end) async {
    try {
      await _followUnsafe(paragraph, start, end);
    } catch (_) {
      // Viewer not laid out yet; the next sentence will try again.
    }
  }

  Future<void> _followUnsafe(int paragraph, int start, int end) async {
    final src = _sourceOf(paragraph);
    if (src == null || !_ctl.isReady) return;
    final pageRect = src.page - 1 < _ctl.layout.pageLayouts.length ? _ctl.layout.pageLayouts[src.page - 1] : null;
    final text = await _textOf(src.page);
    if (!mounted) return;
    Rect? target;
    if (pageRect != null && text != null && src.hasPositions) {
      final page = _ctl.document.pages[src.page - 1];
      for (final r in _sentenceRects(src, start, end, text, page, pageRect)) {
        target = target == null ? r : target.expandToInclude(r);
      }
    }
    if (target != null) {
      final visible = _ctl.visibleRect.deflate(24);
      if (!visible.contains(target.topLeft) || !visible.contains(target.bottomRight)) {
        await _ctl.ensureVisible(target, margin: 80, duration: const Duration(milliseconds: 300));
      }
    } else if (_ctl.pageNumber != src.page) {
      await _ctl.goToPage(pageNumber: src.page, anchor: PdfPageAnchor.top);
    }
  }

  Future<PdfPageRawText?> _textOf(int pageNumber) async {
    if (_texts.containsKey(pageNumber)) return _texts[pageNumber];
    if (!_ctl.isReady || pageNumber < 1 || pageNumber > _ctl.document.pages.length) return null;
    final t = await _ctl.document.pages[pageNumber - 1].loadText();
    _texts[pageNumber] = t;
    return t;
  }

  void _ensureText(int pageNumber) {
    if (_texts.containsKey(pageNumber) || _loading.contains(pageNumber)) return;
    _loading.add(pageNumber);
    _textOf(pageNumber).then((_) {
      _loading.remove(pageNumber);
      if (mounted) _ctl.invalidate();
    });
  }

  /// Rectangles (document coordinates) covering [start, end) of a paragraph,
  /// merged line by line.
  List<Rect> _sentenceRects(PdfTextSource src, int start, int end, PdfPageRawText text, PdfPage page, Rect pageRect) {
    final out = <Rect>[];
    Rect? cur;
    final e = end.clamp(0, src.charIndex.length);
    for (var k = start.clamp(0, e); k < e; k++) {
      final ci = src.charIndex[k];
      if (ci < 0 || ci >= text.charRects.length) continue;
      final pr = text.charRects[ci];
      if (pr.width <= 0 || pr.height <= 0) continue;
      final r = pr.toRectInDocument(page: page, pageRect: pageRect);
      if (cur != null &&
          (r.center.dy - cur.center.dy).abs() < cur.height * 0.6 &&
          (r.left - cur.right) < cur.height * 3 &&
          (cur.left - r.right) < cur.height * 3) {
        cur = cur.expandToInclude(r);
      } else {
        if (cur != null) out.add(cur);
        cur = r;
      }
    }
    if (cur != null) out.add(cur);
    return out;
  }

  void _paint(ui.Canvas canvas, Rect pageRect, PdfPage page) {
    final r = _reader;
    final seg = r?.currentSegment;
    if (r == null || seg == null) return;
    final src = _sourceOf(seg.paragraph);
    if (src == null || src.page != page.pageNumber || !src.hasPositions) return;
    final text = _texts[page.pageNumber];
    if (text == null) {
      _ensureText(page.pageNumber);
      return;
    }
    final scheme = Theme.of(context).colorScheme;
    final sentence = Paint()..color = scheme.primary.withValues(alpha: 0.18);
    for (final rect in _sentenceRects(src, seg.start, seg.end, text, page, pageRect)) {
      canvas.drawRRect(RRect.fromRectAndRadius(rect.inflate(1.5), const Radius.circular(3)), sentence);
    }
    final w = r.currentWord;
    if (w != null && w.$1 >= seg.start && w.$2 <= seg.end) {
      final word = Paint()..color = const Color(0xFFFFC107).withValues(alpha: 0.45);
      for (final rect in _sentenceRects(src, w.$1, w.$2, text, page, pageRect)) {
        canvas.drawRRect(RRect.fromRectAndRadius(rect.inflate(1.5), const Radius.circular(3)), word);
      }
    }
  }

  /// Tap a line on the page → start reading there.
  bool _onTap(BuildContext context, PdfViewerController controller, PdfViewerGeneralTapHandlerDetails details) {
    if (details.type != PdfViewerGeneralTapType.tap) return false;
    final doc = _doc;
    final reader = _reader;
    if (doc == null || reader == null) return false;
    final hit = controller.getPdfPageHitTestResult(details.documentPosition, useDocumentLayoutCoordinates: true);
    if (hit == null) return false;
    final pageNo = hit.page.pageNumber;
    final text = _texts[pageNo];
    if (text == null) {
      _ensureText(pageNo);
    }

    // Nearest character on the page.
    var bestChar = -1;
    if (text != null) {
      var bestDist = double.infinity;
      for (var i = 0; i < text.charRects.length; i++) {
        final cr = text.charRects[i];
        if (cr.width <= 0) continue;
        if (cr.containsPoint(hit.offset, margin: 1)) {
          bestChar = i;
          break;
        }
        final cx = (cr.left + cr.right) / 2, cy = (cr.top + cr.bottom) / 2;
        final d = (cx - hit.offset.x) * (cx - hit.offset.x) + (cy - hit.offset.y) * (cy - hit.offset.y) * 4;
        if (d < bestDist) {
          bestDist = d;
          bestChar = i;
        }
      }
    }

    // Paragraph + offset containing that character.
    int? firstOnPage;
    for (var p = 0; p < doc.pdfSources.length; p++) {
      final src = doc.pdfSources[p];
      if (src.page != pageNo) continue;
      firstOnPage ??= p;
      if (bestChar < 0 || !src.hasPositions) continue;
      for (var k = 0; k < src.charIndex.length; k++) {
        if (src.charIndex[k] == bestChar) {
          final s = doc.segmentAt(p, k);
          if (s >= 0) reader.play(s);
          return true;
        }
      }
    }
    if (firstOnPage != null) {
      reader.playFromParagraph(firstOnPage);
      return true;
    }
    return false;
  }

  @override
  Widget build(BuildContext context) {
    final reader = AppScope.of(context).reader;
    final doc = reader.document!;
    if (_doc != doc) {
      _doc = doc;
      _texts.clear();
      _lastIndex = -1;
    }
    final seg = reader.currentSegment;
    final initialPage = seg == null ? 1 : (_sourceOf(seg.paragraph)?.page ?? 1);
    return Column(
      children: [
        Material(
          color: Theme.of(context).colorScheme.surfaceContainerHighest,
          child: Padding(
            padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 6),
            child: Row(children: [
              const Icon(Icons.touch_app, size: 18),
              const SizedBox(width: 8),
              Expanded(
                child: Text(
                  doc.ocrPages.isNotEmpty
                      ? 'লাইনে ট্যাপ করলে সেখান থেকে পড়বে • OCR পৃষ্ঠায় লাইন চিহ্নিত হয় না'
                      : 'লাইনে ট্যাপ করলে সেখান থেকে পড়বে',
                  style: Theme.of(context).textTheme.bodySmall,
                ),
              ),
            ]),
          ),
        ),
        Expanded(
          child: PdfViewer.file(
            doc.sourcePath!,
            controller: _ctl,
            initialPageNumber: initialPage,
            params: PdfViewerParams(
              backgroundColor: Theme.of(context).colorScheme.surfaceContainerLow,
              pagePaintCallbacks: [_paint],
              onGeneralTap: _onTap,
              onViewerReady: (document, controller) {
                _ready = true;
                final s = reader.currentSegment;
                if (s != null) {
                  final src = _sourceOf(s.paragraph);
                  if (src != null) _ensureText(src.page);
                }
              },
            ),
          ),
        ),
      ],
    );
  }
}
