import 'dart:async';
import 'dart:convert';
import 'dart:io';

import 'package:flutter/services.dart';
import 'package:http/http.dart' as http;
import 'package:path_provider/path_provider.dart';

import '../settings.dart';

class OcrException implements Exception {
  OcrException(this.message);
  final String message;
  @override
  String toString() => message;
}

/// Downloads and stores Tesseract language models (tessdata).
class TessdataManager {
  static const languages = ['ben', 'ara', 'eng'];

  /// Approximate download sizes in MB, shown to the user.
  static const sizesMb = {
    'fast': {'ben': 0.9, 'ara': 1.4, 'eng': 4.1},
    'best': {'ben': 11.0, 'ara': 12.6, 'eng': 15.4},
  };

  Future<Directory> root(String model) async {
    final base = await getApplicationSupportDirectory();
    // Tesseract expects <dataPath>/tessdata/<lang>.traineddata
    final d = Directory('${base.path}${Platform.pathSeparator}ocr_$model${Platform.pathSeparator}tessdata');
    await d.create(recursive: true);
    return d;
  }

  Future<List<String>> missing(String model) async {
    final d = await root(model);
    final out = <String>[];
    for (final l in languages) {
      final f = File('${d.path}${Platform.pathSeparator}$l.traineddata');
      if (!await f.exists() || await f.length() < 100000) out.add(l);
    }
    return out;
  }

  /// Downloads missing models from the official tesseract-ocr GitHub repos.
  Future<void> download(String model, {void Function(String lang, double progress)? onProgress}) async {
    final d = await root(model);
    final repo = model == 'fast' ? 'tessdata_fast' : 'tessdata_best';
    final client = http.Client();
    try {
      for (final l in await missing(model)) {
        final url = Uri.parse('https://raw.githubusercontent.com/tesseract-ocr/$repo/main/$l.traineddata');
        final req = await client.send(http.Request('GET', url)).timeout(const Duration(seconds: 60));
        if (req.statusCode != 200) throw OcrException('Download failed for $l (HTTP ${req.statusCode})');
        final total = req.contentLength ?? 0;
        final tmp = File('${d.path}${Platform.pathSeparator}$l.traineddata.part');
        final sink = tmp.openWrite();
        var got = 0;
        await for (final chunk in req.stream) {
          sink.add(chunk);
          got += chunk.length;
          if (total > 0) onProgress?.call(l, got / total);
        }
        await sink.close();
        await tmp.rename('${d.path}${Platform.pathSeparator}$l.traineddata');
        onProgress?.call(l, 1);
      }
    } on SocketException catch (e) {
      throw OcrException('No internet to download OCR data: ${e.message}');
    } finally {
      client.close();
    }
  }
}

/// OCR for scanned PDF pages and images.
///
/// * Offline – Tesseract 5 (LSTM) with ben+ara+eng models:
///     Android: bundled Tesseract4Android library (native channel).
///     Windows: tesseract.exe (UB Mannheim build) found on the PC.
/// * Online – Google Cloud Vision DOCUMENT_TEXT_DETECTION (API key).
class OcrService {
  OcrService(this.settings);

  final AppSettings settings;
  final tessdata = TessdataManager();
  static const _ch = MethodChannel('smart_voice_reader/ocr');

  static const tessLangs = 'ben+ara+eng';

  /// Locates tesseract.exe on Windows.
  Future<String?> findTesseract() async {
    if (!Platform.isWindows) return null;
    final custom = settings.tesseractPath;
    if (custom.isNotEmpty && await File(custom).exists()) return custom;
    final candidates = [
      r'C:\Program Files\Tesseract-OCR\tesseract.exe',
      r'C:\Program Files (x86)\Tesseract-OCR\tesseract.exe',
      if (Platform.environment['LOCALAPPDATA'] != null)
        '${Platform.environment['LOCALAPPDATA']}\\Programs\\Tesseract-OCR\\tesseract.exe',
    ];
    for (final c in candidates) {
      if (await File(c).exists()) return c;
    }
    try {
      final r = await Process.run('where', ['tesseract'], runInShell: true);
      if (r.exitCode == 0) {
        final first = (r.stdout as String).split(RegExp(r'[\r\n]+')).firstWhere((l) => l.trim().isNotEmpty, orElse: () => '');
        if (first.isNotEmpty) return first.trim();
      }
    } catch (_) {}
    return null;
  }

  Future<bool> offlineReady() async {
    if ((await tessdata.missing(settings.tessModel)).isNotEmpty) return false;
    if (Platform.isWindows) return await findTesseract() != null;
    return Platform.isAndroid;
  }

  bool get onlineReady => settings.googleKey.isNotEmpty;

  /// Human readable status for the settings screen.
  Future<String> status() async {
    final miss = await tessdata.missing(settings.tessModel);
    final parts = <String>[];
    parts.add(miss.isEmpty ? 'Tesseract models (${settings.tessModel}): ✔' : 'Tesseract models missing: ${miss.join(', ')}');
    if (Platform.isWindows) {
      final exe = await findTesseract();
      parts.add(exe != null ? 'tesseract.exe: $exe' : 'tesseract.exe not found');
    }
    parts.add(onlineReady ? 'Google Vision: key set' : 'Google Vision: no key');
    return parts.join('\n');
  }

  /// Recognizes text in a PNG/JPG file.
  Future<String> recognizeFile(String imagePath) async {
    final mode = settings.ocrMode;
    if (mode == OcrMode.off) throw OcrException('OCR is turned off in Settings');
    final offline = await offlineReady();
    if (mode == OcrMode.offline || (mode == OcrMode.auto && offline)) {
      if (!offline) {
        throw OcrException(Platform.isWindows
            ? 'Offline OCR not ready: install Tesseract (winget install UB-Mannheim.TesseractOCR) and download the language models in Settings → OCR.'
            : 'Offline OCR not ready: download the language models in Settings → OCR.');
      }
      return _tesseract(imagePath);
    }
    if (!onlineReady) {
      throw OcrException('No OCR available: download offline models or set a Google API key (Settings → OCR).');
    }
    return _vision(imagePath);
  }

  Future<String> _tesseract(String imagePath) async {
    final dataDir = await tessdata.root(settings.tessModel);
    if (Platform.isAndroid) {
      try {
        final t = await _ch.invokeMethod<String>('recognize', {
          'dataPath': dataDir.parent.path,
          'lang': tessLangs,
          'imagePath': imagePath,
        });
        return t ?? '';
      } on PlatformException catch (e) {
        throw OcrException('Tesseract: ${e.message ?? e.code}');
      }
    }
    final exe = await findTesseract();
    if (exe == null) throw OcrException('tesseract.exe not found');
    final r = await Process.run(
      exe,
      [imagePath, 'stdout', '-l', tessLangs, '--tessdata-dir', dataDir.path, '--psm', '3', '-c', 'preserve_interword_spaces=1'],
      stdoutEncoding: utf8,
      stderrEncoding: utf8,
    );
    if (r.exitCode != 0) throw OcrException('tesseract failed: ${(r.stderr as String).trim()}');
    return r.stdout as String;
  }

  Future<String> _vision(String imagePath) async {
    final bytes = await File(imagePath).readAsBytes();
    final body = {
      'requests': [
        {
          'image': {'content': base64Encode(bytes)},
          'features': [
            {'type': 'DOCUMENT_TEXT_DETECTION'}
          ],
          'imageContext': {
            'languageHints': ['bn', 'ar', 'en']
          },
        }
      ]
    };
    http.Response r;
    try {
      r = await http
          .post(Uri.parse('https://vision.googleapis.com/v1/images:annotate?key=${Uri.encodeQueryComponent(settings.googleKey)}'),
              headers: {'Content-Type': 'application/json'}, body: jsonEncode(body))
          .timeout(const Duration(seconds: 90));
    } on SocketException catch (e) {
      throw OcrException('No internet for online OCR: ${e.message}');
    } on TimeoutException {
      throw OcrException('Online OCR timed out');
    }
    if (r.statusCode != 200) {
      throw OcrException('Google Vision HTTP ${r.statusCode}: ${r.body.length > 200 ? r.body.substring(0, 200) : r.body}');
    }
    final j = jsonDecode(utf8.decode(r.bodyBytes)) as Map;
    final resp = (j['responses'] as List).first as Map;
    if (resp['error'] != null) throw OcrException('Google Vision: ${(resp['error'] as Map)['message']}');
    return ((resp['fullTextAnnotation'] as Map?)?['text'] as String?) ?? '';
  }
}
