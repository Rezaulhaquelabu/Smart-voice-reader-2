import 'dart:typed_data';

import 'package:archive/archive.dart';
import 'package:xml/xml.dart';

import 'zip_util.dart';

/// Extracts paragraphs from Office Open XML (.docx) files: body text,
/// tables, text boxes, headers/footers are skipped, footnotes appended.
class DocxExtractor {
  static List<String> extract(Uint8List bytes) {
    final archive = ZipDecoder().decodeBytes(bytes);
    final main = zipText(archive, 'word/document.xml');
    if (main == null) {
      throw const FormatException('Not a valid .docx file (word/document.xml missing)');
    }
    final out = <String>[];
    _collect(XmlDocument.parse(main), out);
    final foot = zipText(archive, 'word/footnotes.xml');
    if (foot != null) {
      final notes = <String>[];
      _collect(XmlDocument.parse(foot), notes);
      out.addAll(notes.where((n) => n.trim().isNotEmpty));
    }
    return out;
  }

  static void _collect(XmlNode root, List<String> out) {
    final stack = <StringBuffer>[];

    void walk(XmlNode node) {
      if (node is! XmlElement) return;
      final name = node.name.local;
      switch (name) {
        case 'p':
          stack.add(StringBuffer());
          for (final c in node.children) {
            walk(c);
          }
          out.add(stack.removeLast().toString());
          return;
        case 't':
          if (stack.isNotEmpty) stack.last.write(node.innerText);
          return;
        case 'tab':
          if (stack.isNotEmpty && node.parentElement?.name.local == 'r') {
            stack.last.write('\t');
          }
          return;
        case 'br':
        case 'cr':
          if (stack.isNotEmpty) stack.last.write('\n');
          return;
        case 'noBreakHyphen':
          if (stack.isNotEmpty) stack.last.write('-');
          return;
        // Deleted revisions, field codes and drawing fallbacks are not read.
        case 'delText':
        case 'instrText':
        case 'Fallback':
        case 'rPr':
        case 'pPr':
          return;
      }
      for (final c in node.children) {
        walk(c);
      }
    }

    walk(root is XmlDocument ? root.rootElement : root);
  }
}
