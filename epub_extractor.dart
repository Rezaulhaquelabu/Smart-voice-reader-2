import 'dart:typed_data';

import 'package:archive/archive.dart';
import 'package:xml/xml.dart';

import 'html_extractor.dart';
import 'zip_util.dart';

class EpubContent {
  EpubContent(this.title, this.paragraphs);
  final String? title;
  final List<String> paragraphs;
}

/// Reads EPUB 2/3 books in spine (reading) order.
class EpubExtractor {
  static EpubContent extract(Uint8List bytes) {
    final archive = ZipDecoder().decodeBytes(bytes);
    final container = zipText(archive, 'META-INF/container.xml');
    if (container == null) {
      throw const FormatException('Not an EPUB (META-INF/container.xml missing)');
    }
    final rootPath = XmlDocument.parse(container)
        .descendants
        .whereType<XmlElement>()
        .firstWhere((e) => e.name.local == 'rootfile',
            orElse: () => throw const FormatException('EPUB rootfile missing'))
        .getAttribute('full-path');
    if (rootPath == null) throw const FormatException('EPUB rootfile path missing');
    final opfText = zipText(archive, rootPath);
    if (opfText == null) throw FormatException('EPUB package $rootPath missing');
    final opf = XmlDocument.parse(opfText);
    final baseDir = rootPath.contains('/') ? rootPath.substring(0, rootPath.lastIndexOf('/') + 1) : '';

    String? title;
    final manifest = <String, (String href, String type)>{};
    final spine = <String>[];
    for (final e in opf.descendants.whereType<XmlElement>()) {
      switch (e.name.local) {
        case 'title':
          title ??= e.innerText.trim();
        case 'item':
          final id = e.getAttribute('id');
          final href = e.getAttribute('href');
          if (id != null && href != null) {
            manifest[id] = (href, e.getAttribute('media-type') ?? '');
          }
        case 'itemref':
          final idref = e.getAttribute('idref');
          if (idref != null && e.getAttribute('linear') != 'no') spine.add(idref);
      }
    }

    final paragraphs = <String>[];
    for (final id in spine) {
      final item = manifest[id];
      if (item == null) continue;
      if (!(item.$2.contains('html') || item.$1.endsWith('.xhtml') || item.$1.endsWith('.html') || item.$1.endsWith('.htm'))) {
        continue;
      }
      final href = item.$1.split('#').first;
      String decoded;
      try {
        decoded = Uri.decodeFull(href);
      } on ArgumentError {
        decoded = href; // a literal '%' in the file name
      }
      final path = _resolve(baseDir, decoded);
      final bytes = zipBytes(archive, path);
      if (bytes == null) continue;
      paragraphs.addAll(HtmlExtractor.extract(HtmlExtractor.decode(bytes)));
    }
    return EpubContent(title, paragraphs);
  }

  static String _resolve(String base, String href) {
    final parts = <String>[];
    for (final p in '$base$href'.split('/')) {
      if (p == '..') {
        if (parts.isNotEmpty) parts.removeLast();
      } else if (p != '.' && p.isNotEmpty) {
        parts.add(p);
      }
    }
    return parts.join('/');
  }
}
