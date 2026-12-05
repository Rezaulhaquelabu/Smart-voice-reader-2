import '../text/arabic_normalizer.dart';

/// A paragraph built from PDF page text, with the source index of every
/// UTF-16 unit (so the reader can highlight it on the original page).
class MappedParagraph {
  MappedParagraph(this.text, this.sourceIndex);
  final String text;
  final List<int> sourceIndex;
}

/// Turns raw PDF page text into readable paragraphs while remembering where
/// every character came from:
///  * Arabic presentation forms → normal letters (index kept per letter)
///  * runs of spaces/tabs collapse to one space, lines are trimmed
///  * a line not ending a sentence continues the paragraph
///  * "hyphen-\nated" words are joined
class PdfParagraphBuilder {
  static List<MappedParagraph> build(String raw) {
    // 1. Split into lines of (char, sourceIndex), normalizing as we go.
    final lines = <List<(int, int)>>[];
    var cur = <(int, int)>[];
    for (var i = 0; i < raw.length; i++) {
      final c = raw.codeUnitAt(i);
      if (c == 0x0A || c == 0x0D) {
        lines.add(cur);
        cur = <(int, int)>[];
        if (c == 0x0D && i + 1 < raw.length && raw.codeUnitAt(i + 1) == 0x0A) i++;
        continue;
      }
      final isSpace = c == 0x20 || c == 0x09 || c == 0xA0 || c == 0x0C;
      if (isSpace) {
        if (cur.isNotEmpty && cur.last.$1 != 0x20) cur.add((0x20, i));
        continue;
      }
      final m = ArabicNormalizer.mapUnit(c);
      if (m == null) {
        cur.add((c, i));
      } else {
        for (final u in m.codeUnits) {
          cur.add((u, i));
        }
      }
    }
    lines.add(cur);

    // 2. Join lines into paragraphs.
    final out = <MappedParagraph>[];
    var buf = <(int, int)>[];

    void flush() {
      while (buf.isNotEmpty && buf.last.$1 == 0x20) {
        buf.removeLast();
      }
      if (buf.isNotEmpty) {
        out.add(MappedParagraph(
          String.fromCharCodes(buf.map((e) => e.$1)),
          [for (final e in buf) e.$2],
        ));
      }
      buf = <(int, int)>[];
    }

    for (var line in lines) {
      // trim
      var a = 0, b = line.length;
      while (a < b && line[a].$1 == 0x20) {
        a++;
      }
      while (b > a && line[b - 1].$1 == 0x20) {
        b--;
      }
      line = line.sublist(a, b);
      if (line.isEmpty) {
        flush();
        continue;
      }
      if (buf.isNotEmpty) {
        final prevText = String.fromCharCodes(buf.map((e) => e.$1));
        final endsSentence = RegExp(r'[.!?।॥؟۔:]["”’)\]]*$').hasMatch(prevText);
        if (endsSentence && prevText.length > 60) {
          flush();
        } else if (prevText.endsWith('-') && !prevText.endsWith(' -')) {
          buf.removeLast(); // join hyphenated word
        } else {
          buf.add((0x20, buf.last.$2));
        }
      }
      buf.addAll(line);
    }
    flush();
    return out;
  }
}
