import 'dart:typed_data';

/// Reader for legacy Word 97-2003 binary documents (.doc).
///
/// Implements the parts of [MS-CFB] (compound file) and [MS-DOC]
/// (FIB + piece table) needed to recover the main document text.
/// Unicode pieces (Bangla, Arabic) are read as UTF-16; "compressed"
/// pieces are Windows-1252.
class DocExtractor {
  static List<String> extract(Uint8List bytes) {
    final cfb = CompoundFile(bytes);
    final word = cfb.stream('WordDocument');
    if (word == null) {
      throw const FormatException('Not a Word .doc file (WordDocument stream missing)');
    }
    final wd = ByteData.sublistView(word);
    if (wd.getUint16(0, Endian.little) != 0xA5EC) {
      throw const FormatException('Unsupported Word file (bad FIB signature)');
    }
    final flags = wd.getUint16(0x0A, Endian.little);
    if (flags & 0x0100 != 0) {
      throw const FormatException('This .doc file is password-protected/encrypted');
    }
    final tableName = (flags & 0x0200) != 0 ? '1Table' : '0Table';
    final table = cfb.stream(tableName);
    if (table == null) throw FormatException('Missing $tableName stream');

    // Locate FibRgLw97 and FibRgFcLcb97 using the variable-length counts.
    var pos = 32;
    final csw = wd.getUint16(pos, Endian.little);
    pos += 2 + csw * 2;
    final cslw = wd.getUint16(pos, Endian.little);
    final rgLw = pos + 2;
    final ccpText = wd.getUint32(rgLw + 3 * 4, Endian.little);
    pos += 2 + cslw * 4;
    pos += 2; // cbRgFcLcb
    final fcClx = wd.getUint32(pos + 33 * 8, Endian.little);
    final lcbClx = wd.getUint32(pos + 33 * 8 + 4, Endian.little);
    if (lcbClx == 0 || fcClx + lcbClx > table.length) {
      throw const FormatException('Word piece table not found');
    }

    final text = _readPieces(word, table, fcClx, lcbClx, ccpText);
    return _paragraphs(text);
  }

  static String _readPieces(
      Uint8List word, Uint8List table, int fcClx, int lcbClx, int ccpText) {
    final td = ByteData.sublistView(table);
    var p = fcClx;
    final end = fcClx + lcbClx;
    while (p < end && table[p] == 0x01) {
      final cb = td.getInt16(p + 1, Endian.little);
      p += 3 + cb;
    }
    if (p >= end || table[p] != 0x02) {
      throw const FormatException('Invalid Clx structure');
    }
    final lcb = td.getUint32(p + 1, Endian.little);
    final plc = p + 5;
    final n = (lcb - 4) ~/ 12;
    final sb = StringBuffer();
    var produced = 0;
    for (var i = 0; i < n && produced < ccpText; i++) {
      final cpStart = td.getUint32(plc + i * 4, Endian.little);
      final cpEnd = td.getUint32(plc + (i + 1) * 4, Endian.little);
      final pcd = plc + (n + 1) * 4 + i * 8;
      final fcRaw = td.getUint32(pcd + 2, Endian.little);
      final compressed = (fcRaw & 0x40000000) != 0;
      var count = cpEnd - cpStart;
      if (produced + count > ccpText) count = ccpText - produced;
      if (count <= 0) continue;
      if (compressed) {
        final off = (fcRaw & 0x3FFFFFFF) ~/ 2;
        for (var k = 0; k < count && off + k < word.length; k++) {
          sb.writeCharCode(_cp1252(word[off + k]));
        }
      } else {
        final off = fcRaw;
        for (var k = 0; k < count && off + 2 * k + 1 < word.length; k++) {
          sb.writeCharCode(word[off + 2 * k] | (word[off + 2 * k + 1] << 8));
        }
      }
      produced += count;
    }
    return sb.toString();
  }

  /// Converts Word control characters and removes field codes.
  static List<String> _paragraphs(String raw) {
    final out = <String>[];
    final cur = StringBuffer();
    // Field nesting: true = inside field code (hidden), false = in result.
    final fieldStack = <bool>[];
    bool hidden() => fieldStack.contains(true);
    for (final c in raw.runes) {
      switch (c) {
        case 0x13: // field begin
          fieldStack.add(true);
          continue;
        case 0x14: // field separator
          if (fieldStack.isNotEmpty) fieldStack[fieldStack.length - 1] = false;
          continue;
        case 0x15: // field end
          if (fieldStack.isNotEmpty) fieldStack.removeLast();
          continue;
      }
      if (hidden()) continue;
      switch (c) {
        case 0x0D:
        case 0x0C:
          out.add(cur.toString());
          cur.clear();
        case 0x07: // table cell / row end
          cur.write('\t');
        case 0x0B:
          cur.write('\n');
        case 0x09:
          cur.write('\t');
        case 0x1E:
          cur.write('-');
        case 0x1F:
        case 0x01:
        case 0x02:
        case 0x05:
        case 0x08:
          break;
        default:
          if (c >= 0x20) cur.writeCharCode(c);
      }
    }
    if (cur.isNotEmpty) out.add(cur.toString());
    return out.map((p) => p.replaceAll(RegExp(r'\t+$'), '')).toList();
  }

  static const _high = [
    0x20AC, 0x81, 0x201A, 0x0192, 0x201E, 0x2026, 0x2020, 0x2021, //
    0x02C6, 0x2030, 0x0160, 0x2039, 0x0152, 0x8D, 0x017D, 0x8F,
    0x90, 0x2018, 0x2019, 0x201C, 0x201D, 0x2022, 0x2013, 0x2014,
    0x02DC, 0x2122, 0x0161, 0x203A, 0x0153, 0x9D, 0x017E, 0x0178,
  ];
  static int _cp1252(int b) => b >= 0x80 && b < 0xA0 ? _high[b - 0x80] : b;
}

/// Minimal OLE2 / Compound File Binary reader (read-only).
class CompoundFile {
  CompoundFile(this.data) : _bd = ByteData.sublistView(data) {
    const sig = [0xD0, 0xCF, 0x11, 0xE0, 0xA1, 0xB1, 0x1A, 0xE1];
    if (data.length < 512) throw const FormatException('File too small');
    for (var i = 0; i < 8; i++) {
      if (data[i] != sig[i]) {
        throw const FormatException('Not an OLE compound file');
      }
    }
    sectorSize = 1 << _u16(0x1E);
    miniSectorSize = 1 << _u16(0x20);
    final numFat = _u32(0x2C);
    final firstDir = _u32(0x30);
    miniCutoff = _u32(0x38);
    final firstMiniFat = _u32(0x3C);
    var difatSector = _u32(0x44);

    // FAT sector list from header DIFAT + DIFAT chain.
    final fatSectors = <int>[];
    for (var i = 0; i < 109 && fatSectors.length < numFat; i++) {
      final s = _u32(0x4C + i * 4);
      if (s < 0xFFFFFFFA) fatSectors.add(s);
    }
    var guard = 0;
    while (difatSector < 0xFFFFFFFA && fatSectors.length < numFat && guard++ < 100000) {
      final base = _off(difatSector);
      final per = sectorSize ~/ 4 - 1;
      for (var i = 0; i < per && fatSectors.length < numFat; i++) {
        final s = _u32(base + i * 4);
        if (s < 0xFFFFFFFA) fatSectors.add(s);
      }
      difatSector = _u32(base + per * 4);
    }
    final per = sectorSize ~/ 4;
    _fat = Uint32List(fatSectors.length * per);
    for (var i = 0; i < fatSectors.length; i++) {
      final base = _off(fatSectors[i]);
      for (var k = 0; k < per; k++) {
        _fat[i * per + k] = base + k * 4 + 4 <= data.length ? _u32(base + k * 4) : 0xFFFFFFFE;
      }
    }

    // Directory entries.
    final dir = _readChain(firstDir, -1);
    final dd = ByteData.sublistView(dir);
    for (var off = 0; off + 128 <= dir.length; off += 128) {
      final nameLen = dd.getUint16(off + 64, Endian.little);
      final type = dir[off + 66];
      if (type == 0 || nameLen < 2) continue;
      final units = <int>[];
      for (var k = 0; k < (nameLen ~/ 2) - 1; k++) {
        units.add(dd.getUint16(off + k * 2, Endian.little));
      }
      _entries.add(_DirEntry(
        String.fromCharCodes(units),
        type,
        dd.getUint32(off + 116, Endian.little),
        dd.getUint32(off + 120, Endian.little),
      ));
    }

    final root = _entries.firstWhere((e) => e.type == 5,
        orElse: () => throw const FormatException('No root entry'));
    _miniStream = _readChain(root.start, root.size);
    if (firstMiniFat < 0xFFFFFFFA) {
      final mf = _readChain(firstMiniFat, -1);
      final mfd = ByteData.sublistView(mf);
      _miniFat = Uint32List(mf.length ~/ 4);
      for (var i = 0; i < _miniFat.length; i++) {
        _miniFat[i] = mfd.getUint32(i * 4, Endian.little);
      }
    }
  }

  final Uint8List data;
  final ByteData _bd;
  late final int sectorSize;
  late final int miniSectorSize;
  late final int miniCutoff;
  late final Uint32List _fat;
  Uint32List _miniFat = Uint32List(0);
  late final Uint8List _miniStream;
  final _entries = <_DirEntry>[];

  List<String> get streamNames =>
      _entries.where((e) => e.type == 2).map((e) => e.name).toList();

  Uint8List? stream(String name) {
    final e = _entries.where((e) => e.type == 2 && e.name == name).firstOrNull;
    if (e == null) return null;
    if (e.size < miniCutoff) return _readMini(e.start, e.size);
    return _readChain(e.start, e.size);
  }

  int _u16(int o) => _bd.getUint16(o, Endian.little);
  int _u32(int o) => _bd.getUint32(o, Endian.little);
  int _off(int sector) => (sector + 1) * sectorSize;

  Uint8List _readChain(int start, int size) {
    final b = BytesBuilder(copy: false);
    var s = start;
    var guard = 0;
    while (s < 0xFFFFFFFA && s < _fat.length && guard++ < 10000000) {
      final o = _off(s);
      if (o >= data.length) break;
      final e = (o + sectorSize).clamp(0, data.length);
      b.add(Uint8List.sublistView(data, o, e));
      if (size >= 0 && b.length >= size) break;
      s = _fat[s];
    }
    final all = b.takeBytes();
    return size >= 0 && all.length > size ? Uint8List.sublistView(all, 0, size) : all;
  }

  Uint8List _readMini(int start, int size) {
    final b = BytesBuilder(copy: false);
    var s = start;
    var guard = 0;
    while (s < 0xFFFFFFFA && s < _miniFat.length && guard++ < 10000000) {
      final o = s * miniSectorSize;
      if (o >= _miniStream.length) break;
      final e = (o + miniSectorSize).clamp(0, _miniStream.length);
      b.add(Uint8List.sublistView(_miniStream, o, e));
      if (b.length >= size) break;
      s = _miniFat[s];
    }
    final all = b.takeBytes();
    return all.length > size ? Uint8List.sublistView(all, 0, size) : all;
  }
}

class _DirEntry {
  _DirEntry(this.name, this.type, this.start, this.size);
  final String name;
  final int type;
  final int start;
  final int size;
}
