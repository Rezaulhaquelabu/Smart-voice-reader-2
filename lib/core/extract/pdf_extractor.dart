import 'dart:io';
import 'dart:ui' as ui;

import 'package:path_provider/path_provider.dart';
import 'package:pdfrx/pdfrx.dart';

import '../document.dart';
import '../ocr/ocr_service.dart';
import 'pdf_paragraphs.dart';

class PdfContent {
  PdfContent(this.paragraphs, this.sources, this.ocrPages, this.scannedPages);
  final List<String> paragraphs;

  /// Page + character positions for every paragraph (same length).
  final List<PdfTextSource> sources;
  final List<int> ocrPages;
  final List<int> scannedPages;
}

typedef PdfProgress = void Function(int page, int total, String stage);

/// Extracts PDF text with PDFium (pdfrx). Pages without a usable text layer
/// (scanned pages) are rendered at ~300 DPI and sent to OCR.
class PdfExtractor {
  static Future<PdfContent> extract(
    String path, {
    OcrService? ocr,
    bool forceOcr = false,
    int scannedThreshold = 25,
    PdfProgress? onProgress,
    bool Function()? isCancelled,
  }) async {
    await pdfrxFlutterInitialize();
    final doc = await PdfDocument.openFile(path);
    final paragraphs = <String>[];
    final sources = <PdfTextSource>[];
    final ocrPages = <int>[];
    final scanned = <int>[];
    String? ocrError;
    try {
      final pages = doc.pages;
      for (var i = 0; i < pages.length; i++) {
        if (isCancelled?.call() ?? false) break;
        final page = pages[i];
        onProgress?.call(i + 1, pages.length, 'text');
        final raw = await page.loadText();
        final rawText = raw?.fullText ?? '';
        var mapped = PdfParagraphBuilder.build(rawText);
        var fromOcr = false;
        final meaningful = rawText.replaceAll(RegExp(r'\s'), '').length;
        final needsOcr = forceOcr || meaningful < scannedThreshold;
        if (needsOcr && ocr != null && ocrError == null) {
          onProgress?.call(i + 1, pages.length, 'ocr');
          try {
            final img = await _renderPage(page);
            try {
              final t = await ocr.recognizeFile(img.path);
              if (t.trim().isNotEmpty) {
                mapped = PdfParagraphBuilder.build(t);
                fromOcr = true;
                ocrPages.add(i + 1);
              } else if (meaningful < scannedThreshold) {
                scanned.add(i + 1);
              }
            } finally {
              await img.delete().catchError((_) => img);
            }
          } on OcrException catch (e) {
            // Stop trying OCR on further pages, keep any text layer.
            ocrError = e.message;
            if (meaningful < scannedThreshold) scanned.add(i + 1);
          }
        } else if (needsOcr && meaningful < scannedThreshold) {
          scanned.add(i + 1);
        }
        for (final m in mapped) {
          paragraphs.add(m.text);
          // OCR text has no positions on the page: keep only the page number.
          sources.add(PdfTextSource(i + 1, fromOcr ? const [] : m.sourceIndex));
        }
      }
    } finally {
      await doc.dispose();
    }
    if (ocrError != null && paragraphs.isEmpty) throw OcrException(ocrError);
    return PdfContent(paragraphs, sources, ocrPages, scanned);
  }

  /// Renders a page to a temporary PNG at ~300 DPI (longest side ≤ 3500 px).
  static Future<File> _renderPage(PdfPage page) async {
    var scale = 300 / 72;
    final longest = page.width > page.height ? page.width : page.height;
    if (longest * scale > 3500) scale = 3500 / longest;
    final w = (page.width * scale).round();
    final h = (page.height * scale).round();
    final img = await page.render(
      fullWidth: w.toDouble(),
      fullHeight: h.toDouble(),
      width: w,
      height: h,
      backgroundColor: 0xFFFFFFFF,
    );
    if (img == null) throw OcrException('Could not render PDF page');
    try {
      final uiImage = await img.createImage();
      try {
        final png = await uiImage.toByteData(format: ui.ImageByteFormat.png);
        if (png == null) throw OcrException('PNG encoding failed');
        final dir = await getTemporaryDirectory();
        final f = File('${dir.path}${Platform.pathSeparator}svr_ocr_${DateTime.now().microsecondsSinceEpoch}.png');
        await f.writeAsBytes(png.buffer.asUint8List(png.offsetInBytes, png.lengthInBytes));
        return f;
      } finally {
        uiImage.dispose();
      }
    } finally {
      img.dispose();
    }
  }
}
