import 'dart:convert';
import 'dart:typed_data';

import 'package:html/dom.dart' as dom;
import 'package:html/parser.dart' as html_parser;

import 'txt_extractor.dart';

/// Converts HTML / XHTML into readable paragraphs.
class HtmlExtractor {
  static const _skip = {
    'script', 'style', 'noscript', 'template', 'svg', 'math', 'head', //
    'nav', 'iframe', 'object', 'canvas', 'button', 'select', 'rt', 'rp',
  };

  static const _block = {
    'p', 'div', 'section', 'article', 'header', 'footer', 'aside', 'main', //
    'h1', 'h2', 'h3', 'h4', 'h5', 'h6', 'li', 'ul', 'ol', 'dl', 'dt', 'dd',
    'blockquote', 'pre', 'table', 'tr', 'caption', 'figure', 'figcaption',
    'address', 'hr', 'body', 'html', 'tbody', 'thead', 'tfoot', 'form',
    'fieldset', 'details', 'summary',
  };

  /// Decodes bytes honoring a `<meta charset>` declaration when present.
  static String decode(Uint8List bytes) {
    final head = latin1.decode(bytes.sublist(0, bytes.length < 2048 ? bytes.length : 2048));
    final m = RegExp(r'''charset\s*=\s*["']?([A-Za-z0-9_\-]+)''', caseSensitive: false)
        .firstMatch(head);
    final cs = m?.group(1)?.toLowerCase();
    if (cs == 'windows-1252' || cs == 'iso-8859-1' || cs == 'latin1') {
      return latin1.decode(bytes);
    }
    if (cs != null && cs.startsWith('utf-16')) {
      return TxtExtractor.decode(bytes);
    }
    return TxtExtractor.decode(bytes);
  }

  static List<String> extract(String html) {
    final doc = html_parser.parse(html);
    final root = doc.body ?? doc.documentElement;
    if (root == null) return const [];
    final out = <String>[];
    final buf = StringBuffer();

    void flush() {
      final t = buf.toString().replaceAll(RegExp(r'[ \t\r\f]+'), ' ').trim();
      if (t.isNotEmpty) out.add(t);
      buf.clear();
    }

    void walk(dom.Node n, {bool pre = false}) {
      if (n is dom.Text) {
        buf.write(pre ? n.text : n.text.replaceAll(RegExp(r'\s+'), ' '));
        return;
      }
      if (n is! dom.Element) return;
      final tag = n.localName?.toLowerCase() ?? '';
      if (_skip.contains(tag)) return;
      if (n.attributes['hidden'] != null ||
          (n.attributes['style'] ?? '').replaceAll(' ', '').contains('display:none')) {
        return;
      }
      if (tag == 'br') {
        buf.write('\n');
        return;
      }
      if (tag == 'img') {
        final alt = n.attributes['alt']?.trim();
        if (alt != null && alt.isNotEmpty) buf.write(' $alt ');
        return;
      }
      final isBlock = _block.contains(tag);
      if (isBlock) flush();
      final isPre = pre || tag == 'pre';
      for (final c in n.nodes) {
        walk(c, pre: isPre);
      }
      if (tag == 'td' || tag == 'th') buf.write('\t');
      if (isBlock) flush();
    }

    walk(root);
    flush();
    return out;
  }

  /// Document title from `<title>` or first heading.
  static String? title(String html) {
    final doc = html_parser.parse(html);
    final t = doc.querySelector('title')?.text.trim();
    if (t != null && t.isNotEmpty) return t;
    final h = doc.querySelector('h1')?.text.trim();
    return (h != null && h.isNotEmpty) ? h : null;
  }
}
