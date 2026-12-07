import 'dart:io';

import 'document.dart';
import 'extract/doc_extractor.dart';
import 'extract/docx_extractor.dart';
import 'extract/epub_extractor.dart';
import 'extract/html_extractor.dart';
import 'extract/pdf_extractor.dart';
import 'extract/txt_extractor.dart';
import 'ocr/ocr_service.dart';
import 'text/arabic_normalizer.dart';

class LoadProgress {
  LoadProgress(this.message, [this.fraction]);
  final String message;
  final double? fraction;
}

/// Opens any supported file and returns a [ReaderDocument].
class DocumentLoader {
  DocumentLoader(this.ocr);

  final OcrService ocr;

  static const extensions = ['pdf', 'docx', 'doc', 'txt', 'epub', 'html', 'htm', 'xhtml', 'png', 'jpg', 'jpeg'];

  Future<ReaderDocument> load(
    String path, {
    bool forceOcr = false,
    void Function(LoadProgress)? onProgress,
    bool Function()? isCancelled,
  }) async {
    final file = File(path);
    if (!await file.exists()) throw FileSystemException('File not found', path);
    // Plain file name; never URI-decode it (names may contain '%').
    final name = path.split(RegExp(r'[\\/]')).lastWhere((p) => p.isNotEmpty, orElse: () => path);
    final dot = name.lastIndexOf('.');
    final ext = dot >= 0 ? name.substring(dot + 1).toLowerCase() : '';
    final title = dot > 0 ? name.substring(0, dot) : name;

    switch (ext) {
      case 'txt':
        final text = TxtExtractor.decode(await file.readAsBytes());
        return ReaderDocument(title: title, paragraphs: TxtExtractor.paragraphs(text), sourcePath: path, format: ext);
      case 'docx':
        return ReaderDocument(title: title, paragraphs: DocxExtractor.extract(await file.readAsBytes()), sourcePath: path, format: ext);
      case 'doc':
        final bytes = await file.readAsBytes();
        // Some ".doc" files are really RTF, HTML or DOCX in disguise.
        if (bytes.length > 4 && bytes[0] == 0x50 && bytes[1] == 0x4B) {
          return ReaderDocument(title: title, paragraphs: DocxExtractor.extract(bytes), sourcePath: path, format: 'docx');
        }
        if (bytes.length > 5 && String.fromCharCodes(bytes.sublist(0, 5)) == '{\\rtf') {
          throw const FormatException('This .doc is an RTF file. Open it in Word/LibreOffice and save as .docx.');
        }
        if (bytes.length > 0 && bytes[0] == 0x3C) {
          final html = HtmlExtractor.decode(bytes);
          return ReaderDocument(title: title, paragraphs: HtmlExtractor.extract(html), sourcePath: path, format: 'html');
        }
        return ReaderDocument(title: title, paragraphs: DocExtractor.extract(bytes), sourcePath: path, format: ext);
      case 'epub':
        final e = EpubExtractor.extract(await file.readAsBytes());
        return ReaderDocument(title: e.title?.isNotEmpty == true ? e.title! : title, paragraphs: e.paragraphs, sourcePath: path, format: ext);
      case 'html':
      case 'htm':
      case 'xhtml':
        final html = HtmlExtractor.decode(await file.readAsBytes());
        return ReaderDocument(
            title: HtmlExtractor.title(html) ?? title, paragraphs: HtmlExtractor.extract(html), sourcePath: path, format: 'html');
      case 'pdf':
        final pdf = await PdfExtractor.extract(
          path,
          ocr: ocr,
          forceOcr: forceOcr,
          scannedThreshold: ocr.settings.scannedThreshold,
          isCancelled: isCancelled,
          onProgress: (p, n, stage) => onProgress?.call(
              LoadProgress(stage == 'ocr' ? 'OCR: page $p / $n' : 'Reading page $p / $n', p / n)),
        );
        return ReaderDocument(
          title: title,
          paragraphs: pdf.paragraphs,
          sourcePath: path,
          format: ext,
          ocrPages: pdf.ocrPages,
          scannedPages: pdf.scannedPages,
          pdfSources: pdf.sources,
        );
      case 'png':
      case 'jpg':
      case 'jpeg':
        onProgress?.call(LoadProgress('OCR…'));
        final t = ArabicNormalizer.normalize(await ocr.recognizeFile(path));
        return ReaderDocument(title: title, paragraphs: TxtExtractor.paragraphs(t), sourcePath: path, format: ext, ocrPages: const [1]);
      default:
        throw FormatException('Unsupported file type: .$ext');
    }
  }
}
