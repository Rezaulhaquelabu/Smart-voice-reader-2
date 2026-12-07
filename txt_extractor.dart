import 'dart:convert';
import 'dart:typed_data';

/// Decodes text files: UTF-8 (with/without BOM), UTF-16 LE/BE (BOM or
/// heuristic), falling back to Windows-1252 for legacy English files.
class TxtExtractor {
  static String decode(Uint8List b) {
    if (b.length >= 3 && b[0] == 0xEF && b[1] == 0xBB && b[2] == 0xBF) {
      return utf8.decode(b.sublist(3), allowMalformed: true);
    }
    if (b.length >= 2 && b[0] == 0xFF && b[1] == 0xFE) {
      return decodeUtf16(b.sublist(2), littleEndian: true);
    }
    if (b.length >= 2 && b[0] == 0xFE && b[1] == 0xFF) {
      return decodeUtf16(b.sublist(2), littleEndian: false);
    }
    // UTF-16 without BOM: many zero bytes in alternating positions.
    if (b.length >= 4) {
      var evenZero = 0, oddZero = 0;
      final n = b.length < 2000 ? b.length : 2000;
      for (var i = 0; i + 1 < n; i += 2) {
        if (b[i] == 0) evenZero++;
        if (b[i + 1] == 0) oddZero++;
      }
      if (oddZero > n / 6 && evenZero < n / 40) {
        return decodeUtf16(b, littleEndian: true);
      }
      if (evenZero > n / 6 && oddZero < n / 40) {
        return decodeUtf16(b, littleEndian: false);
      }
    }
    try {
      return utf8.decode(b);
    } on FormatException {
      return _cp1252(b);
    }
  }

  static String decodeUtf16(Uint8List b, {required bool littleEndian}) {
    final units = List<int>.filled(b.length ~/ 2, 0);
    for (var i = 0; i < units.length; i++) {
      final lo = b[2 * i], hi = b[2 * i + 1];
      units[i] = littleEndian ? (hi << 8 | lo) : (lo << 8 | hi);
    }
    return String.fromCharCodes(units);
  }

  static const _cp1252High = [
    0x20AC, 0x81, 0x201A, 0x0192, 0x201E, 0x2026, 0x2020, 0x2021, //
    0x02C6, 0x2030, 0x0160, 0x2039, 0x0152, 0x8D, 0x017D, 0x8F,
    0x90, 0x2018, 0x2019, 0x201C, 0x201D, 0x2022, 0x2013, 0x2014,
    0x02DC, 0x2122, 0x0161, 0x203A, 0x0153, 0x9D, 0x017E, 0x0178,
  ];

  static String _cp1252(Uint8List b) {
    final sb = StringBuffer();
    for (final c in b) {
      sb.writeCharCode(c >= 0x80 && c < 0xA0 ? _cp1252High[c - 0x80] : c);
    }
    return sb.toString();
  }

  /// Splits plain text into paragraphs. Blank lines separate paragraphs;
  /// single line breaks inside a paragraph are kept.
  static List<String> paragraphs(String text) {
    final t = text.replaceAll('\r\n', '\n').replaceAll('\r', '\n');
    final parts = t.split(RegExp(r'\n[ \t]*\n+'));
    final out = <String>[];
    for (final p in parts) {
      // Very long "paragraphs" from files without blank lines are split per line.
      if (p.length > 3000) {
        out.addAll(p.split('\n'));
      } else {
        out.add(p);
      }
    }
    return out;
  }
}
