import 'dart:io';

import 'package:flutter/services.dart';
import 'package:path_provider/path_provider.dart';

import 'tts_models.dart';

/// Android's built-in TextToSpeech (Google Speech Services, Samsung TTS, …)
/// through the app's own platform channel (see MainActivity.kt).
///
/// Each segment is rendered with `synthesizeToFile`, which works offline for
/// any voice whose data is downloaded, and the engine reports exact word
/// positions (`onRangeStart` frame offsets) for highlighting.
class AndroidSystemEngine extends TtsEngine {
  AndroidSystemEngine({String? enginePackage})
      : _enginePackage = (enginePackage == null || enginePackage.isEmpty) ? null : enginePackage;

  static const _ch = MethodChannel('smart_voice_reader/tts');

  List<TtsVoice>? _voices;
  String? _enginePackage;
  int _counter = 0;

  @override
  String get id => EngineIds.system;
  @override
  String get displayName => 'Android TTS (device)';
  @override
  bool get isOnline => false;
  @override
  Set<AudioFormat> get formats => {AudioFormat.wav};

  @override
  Future<bool> isAvailable() async {
    try {
      return await _ch.invokeMethod<bool>('init', {'engine': _enginePackage}) ?? false;
    } on PlatformException {
      return false;
    }
  }

  /// Installed TTS engines: list of (package, label).
  Future<List<(String, String)>> engines() async {
    final list = await _ch.invokeListMethod<Map>('getEngines') ?? const [];
    return [for (final m in list) (m['name'] as String, m['label'] as String)];
  }

  Future<String?> defaultEngine() => _ch.invokeMethod<String>('getDefaultEngine');

  Future<void> setEngine(String? package) async {
    _enginePackage = (package == null || package.isEmpty) ? null : package;
    _voices = null;
    await _ch.invokeMethod('init', {'engine': _enginePackage, 'force': true});
  }

  /// Returns the Android availability code for a locale:
  /// 2 = country+variant, 1 = country, 0 = language available,
  /// -1 = data missing, -2 = not supported.
  Future<int> languageStatus(String locale) async =>
      await _ch.invokeMethod<int>('isLanguageAvailable', {'locale': locale}) ?? -2;

  Future<void> openInstallVoiceData() => _ch.invokeMethod('installVoiceData');
  Future<void> openTtsSettings() => _ch.invokeMethod('openTtsSettings');

  @override
  Future<List<TtsVoice>> voices({bool refresh = false}) async {
    if (_voices != null && !refresh) return _voices!;
    await isAvailable();
    final raw = await _ch.invokeListMethod<Map>('getVoices') ?? const [];
    _voices = [
      for (final v in raw)
        TtsVoice(
          engineId: id,
          id: v['name'] as String,
          name: _prettyName(v['name'] as String),
          locale: (v['locale'] as String).replaceAll('_', '-'),
          offline: !(v['network'] as bool? ?? false),
          installed: !(v['notInstalled'] as bool? ?? false),
          quality: _quality(v['quality'] as int? ?? 0),
        ),
    ]..sort((a, b) => a.locale.compareTo(b.locale));
    return _voices!;
  }

  static String _prettyName(String raw) {
    // e.g. "bn-bd-x-ban-local" → "bn-BD ban (local)"
    final parts = raw.split('-');
    if (parts.length >= 5 && parts[2] == 'x') {
      return '${parts[0]}-${parts[1].toUpperCase()} ${parts[3]} (${parts.sublist(4).join('-')})';
    }
    return raw;
  }

  static String _quality(int q) => switch (q) {
        >= 500 => 'very high',
        >= 400 => 'high',
        >= 300 => 'normal',
        >= 200 => 'low',
        > 0 => 'very low',
        _ => '',
      };

  @override
  Future<SynthResult> synthesize(
    String text,
    TtsVoice voice, {
    double rate = 1.0,
    AudioFormat format = AudioFormat.wav,
  }) async {
    if (!await isAvailable()) {
      throw TtsException('Android TTS engine is not ready');
    }
    final dir = await getTemporaryDirectory();
    final path = '${dir.path}${Platform.pathSeparator}svr_android_${DateTime.now().microsecondsSinceEpoch}_${_counter++}.wav';
    try {
      final res = await _ch.invokeMapMethod<String, dynamic>('synthesize', {
        'text': text,
        'voice': voice.id,
        'locale': voice.locale,
        'rate': rate,
        'path': path,
      });
      final file = File(path);
      if (res == null || !await file.exists()) {
        throw TtsException('Android TTS produced no audio');
      }
      final bytes = await file.readAsBytes();
      await file.delete().catchError((_) => file);
      final sampleRate = _wavRate(bytes);
      final marks = <WordMark>[];
      for (final r in (res['ranges'] as List? ?? const [])) {
        final l = (r as List).cast<int>();
        if (l[2] < 0 || sampleRate <= 0) continue;
        marks.add(WordMark(l[0], l[1], Duration(microseconds: l[2] * 1000000 ~/ sampleRate)));
      }
      return SynthResult(bytes: bytes, format: AudioFormat.wav, marks: marks);
    } on PlatformException catch (e) {
      throw TtsException('Android TTS: ${e.message ?? e.code}');
    }
  }

  static int _wavRate(List<int> b) {
    if (b.length < 28) return 0;
    return b[24] | (b[25] << 8) | (b[26] << 16) | (b[27] << 24);
  }

  Future<void> stop() async {
    try {
      await _ch.invokeMethod('stop');
    } on PlatformException {
      // ignore
    }
  }
}
