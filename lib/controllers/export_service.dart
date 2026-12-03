import 'dart:io';
import 'dart:typed_data';

import 'package:path_provider/path_provider.dart';

import '../core/audio/mp3.dart';
import '../core/audio/wav.dart';
import '../core/audio/wav_writer.dart';
import '../core/document.dart';
import '../core/settings.dart';
import '../core/text/lang.dart';
import '../core/text/language_segmenter.dart';
import '../core/tts/engine_hub.dart';
import '../core/tts/tts_models.dart';
import '../core/tts/windows_system_engine.dart';

class ExportException implements Exception {
  ExportException(this.message);
  final String message;
  @override
  String toString() => message;
}

class ExportResult {
  ExportResult(this.path, this.format, this.duration, this.skipped);
  final String path;
  final AudioFormat format;
  final Duration duration;

  /// Segments without an available voice (not included in the audio).
  final int skipped;
}

typedef ExportProgress = void Function(int done, int total);

/// Renders a document (or a part of it) to one MP3 or WAV file, using the
/// same per-language voices as playback.
class ExportService {
  ExportService(this.hub, this.settings);

  final EngineHub hub;
  final AppSettings settings;

  Lang _lang(TextSegment s) => settings.autoLanguage ? s.lang : settings.fixedLang;

  /// Checks whether [format] can be produced for [doc] on this device.
  /// Returns null when OK, otherwise a message explaining why not.
  Future<String?> check(ReaderDocument doc, AudioFormat format) async {
    if (format == AudioFormat.wav || Platform.isWindows) return null;
    final langs = {for (final s in doc.segments) _lang(s)};
    for (final l in langs) {
      try {
        final (engine, _) = await hub.resolve(l);
        if (!engine.formats.contains(AudioFormat.mp3)) {
          return 'MP3 needs an online voice (Azure/Google) for ${l.nativeName} on Android — '
              'Android cannot encode MP3 offline. Choose WAV, or select an online engine for ${l.nativeName}.';
        }
      } on NoVoiceException {
        // Will be skipped.
      }
    }
    return null;
  }

  Future<ExportResult> export(
    ReaderDocument doc, {
    required AudioFormat format,
    int from = 0,
    int? to,
    ExportProgress? onProgress,
    bool Function()? isCancelled,
  }) async {
    final problem = await check(doc, format);
    if (problem != null) throw ExportException(problem);
    final end = (to ?? doc.segments.length).clamp(0, doc.segments.length);
    final segs = doc.segments.sublist(from.clamp(0, end), end);
    if (segs.isEmpty) throw ExportException('Nothing to export');

    final tmp = await getTemporaryDirectory();
    final stamp = DateTime.now().millisecondsSinceEpoch;
    final rate = settings.speed;

    // Pure MP3 path: every segment comes from an engine that outputs MP3.
    if (format == AudioFormat.mp3 && await _allMp3Capable(segs)) {
      final out = File('${tmp.path}${Platform.pathSeparator}svr_export_$stamp.mp3');
      final sink = out.openWrite();
      var skipped = 0;
      var dur = Duration.zero;
      try {
        for (var i = 0; i < segs.length; i++) {
          if (isCancelled?.call() ?? false) throw ExportException('Cancelled');
          final s = segs[i];
          try {
            final (bytes, fmt, _) = await hub.synthesizeBytes(SpeechText.prepare(s.text, _lang(s)), _lang(s),
                rate: rate, format: AudioFormat.mp3);
            if (fmt != AudioFormat.mp3) throw ExportException('Engine returned $fmt instead of MP3');
            final frames = Mp3.frames(bytes);
            dur += Mp3.duration(frames);
            sink.add(frames);
          } on NoVoiceException {
            skipped++;
          }
          onProgress?.call(i + 1, segs.length);
        }
      } finally {
        await sink.close();
      }
      return ExportResult(out.path, AudioFormat.mp3, dur, skipped);
    }

    // WAV path (also the intermediate for MP3 on Windows).
    final wavPath = '${tmp.path}${Platform.pathSeparator}svr_export_$stamp.wav';
    final writer = await WavFileWriter.create(wavPath);
    var skipped = 0;
    final pause = Duration(milliseconds: settings.sentencePauseMs);
    try {
      for (var i = 0; i < segs.length; i++) {
        if (isCancelled?.call() ?? false) throw ExportException('Cancelled');
        final s = segs[i];
        try {
          final (bytes, fmt, _) = await hub.synthesizeBytes(SpeechText.prepare(s.text, _lang(s)), _lang(s),
              rate: rate, format: AudioFormat.wav);
          if (fmt != AudioFormat.wav) throw ExportException('Engine returned $fmt instead of WAV');
          await writer.add(Wav.parse(Uint8List.fromList(bytes)));
          final nextIsNewParagraph = i + 1 < segs.length && segs[i + 1].paragraph != s.paragraph;
          await writer.addSilence(nextIsNewParagraph ? pause * 2 : pause);
        } on NoVoiceException {
          skipped++;
        }
        onProgress?.call(i + 1, segs.length);
      }
    } finally {
      await writer.close();
    }

    if (format == AudioFormat.wav) {
      return ExportResult(wavPath, AudioFormat.wav, writer.duration, skipped);
    }
    // MP3 on Windows: encode with Media Foundation.
    final sys = hub.system;
    if (sys is! WindowsSystemEngine) {
      throw ExportException('MP3 encoding is not available on this device. Choose WAV.');
    }
    final mp3Path = '${tmp.path}${Platform.pathSeparator}svr_export_$stamp.mp3';
    await sys.wavToMp3(wavPath, mp3Path);
    await File(wavPath).delete().catchError((_) => File(wavPath));
    return ExportResult(mp3Path, AudioFormat.mp3, writer.duration, skipped);
  }

  Future<bool> _allMp3Capable(List<TextSegment> segs) async {
    final langs = {for (final s in segs) _lang(s)};
    for (final l in langs) {
      try {
        final (engine, _) = await hub.resolve(l);
        if (!engine.formats.contains(AudioFormat.mp3)) return false;
      } on NoVoiceException {
        // skipped segments don't matter
      }
    }
    return true;
  }
}
