import 'dart:convert';
import 'dart:typed_data';

import 'package:archive/archive.dart';

/// Raw bytes of a file inside a zip, or null when absent.
Uint8List? zipBytes(Archive archive, String name) {
  var f = archive.findFile(name);
  if (f == null) {
    // Some producers use different case or a leading slash.
    final lower = name.toLowerCase().replaceFirst(RegExp(r'^/'), '');
    for (final e in archive.files) {
      if (e.name.toLowerCase().replaceFirst(RegExp(r'^/'), '') == lower) {
        f = e;
        break;
      }
    }
  }
  if (f == null || !f.isFile) return null;
  final c = f.content as List<int>;
  return c is Uint8List ? c : Uint8List.fromList(c);
}

String? zipText(Archive archive, String name) {
  final b = zipBytes(archive, name);
  if (b == null) return null;
  // Strip UTF-8 BOM if present.
  if (b.length >= 3 && b[0] == 0xEF && b[1] == 0xBB && b[2] == 0xBF) {
    return utf8.decode(b.sublist(3), allowMalformed: true);
  }
  return utf8.decode(b, allowMalformed: true);
}
