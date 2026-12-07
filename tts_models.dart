import 'dart:typed_data';

import '../text/lang.dart';

enum AudioFormat { mp3, wav }

extension AudioFormatX on AudioFormat {
  String get ext => this == AudioFormat.mp3 ? 'mp3' : 'wav';
}

/// Identifiers of the engines the app can use.
class EngineIds {
  /// Built-in OS speech: Android TextToSpeech, or Windows OneCore/SAPI.
  static const system = 'system';

  /// Offline Bangladeshi Bangla voices bundled with the app (sherpa-onnx).
  static const bdvoice = 'bdvoice';
  static const azure = 'azure';
  static const google = 'google';
}

class TtsVoice {
  const TtsVoice({
    required this.engineId,
    required this.id,
    required this.name,
    required this.locale,
    this.gender = '',
    this.offline = true,
    this.installed = true,
    this.quality = '',
  });

  final String engineId;

  /// Engine specific identifier (Android voice name, Windows token id,
  /// Azure ShortName, Google voice name).
  final String id;
  final String name;

  /// BCP-47 locale, e.g. `bn-BD`, `ar-SA`, `en-US`.
  final String locale;
  final String gender;

  /// Whether this voice works without internet.
  final bool offline;

  /// False when the voice data still has to be downloaded (Android).
  final bool installed;
  final String quality;

  Lang? get lang {
    for (final l in Lang.values) {
      if (l.matchesLocale(locale)) return l;
    }
    return null;
  }

  String get label {
    final bits = <String>[
      locale,
      if (gender.isNotEmpty) gender,
      offline ? 'offline' : 'online',
      if (!installed) 'not downloaded',
      if (quality.isNotEmpty) quality,
    ];
    return '$name (${bits.join(', ')})';
  }

  Map<String, dynamic> toJson() => {
        'engineId': engineId,
        'id': id,
        'name': name,
        'locale': locale,
        'gender': gender,
        'offline': offline,
        'installed': installed,
        'quality': quality,
      };

  factory TtsVoice.fromJson(Map<String, dynamic> j) => TtsVoice(
        engineId: j['engineId'] as String,
        id: j['id'] as String,
        name: j['name'] as String,
        locale: j['locale'] as String,
        gender: j['gender'] as String? ?? '',
        offline: j['offline'] as bool? ?? true,
        installed: j['installed'] as bool? ?? true,
        quality: j['quality'] as String? ?? '',
      );

  @override
  bool operator ==(Object other) =>
      other is TtsVoice && other.engineId == engineId && other.id == id;

  @override
  int get hashCode => Object.hash(engineId, id);
}

/// A word (or range) the engine reported, with its start time in the audio.
/// Offsets refer to the text that was sent to the engine.
class WordMark {
  const WordMark(this.start, this.end, this.time);
  final int start;
  final int end;
  final Duration time;
}

/// Synthesized audio for one segment.
class SynthResult {
  SynthResult({
    required this.bytes,
    required this.format,
    this.marks = const [],
  });

  final Uint8List bytes;
  final AudioFormat format;

  /// Exact word timings when the engine provides them (Android, Windows
  /// OneCore). Empty for online engines; the player then estimates.
  final List<WordMark> marks;
}

class TtsException implements Exception {
  TtsException(this.message, {this.retryable = false});
  final String message;
  final bool retryable;
  @override
  String toString() => message;
}

/// Common interface of every speech engine.
abstract class TtsEngine {
  String get id;
  String get displayName;

  /// True when the engine needs internet.
  bool get isOnline;

  /// Whether the engine is usable right now (keys configured, platform OK).
  Future<bool> isAvailable();

  Future<List<TtsVoice>> voices({bool refresh = false});

  /// Synthesizes [text] with [voice]. [rate] 1.0 = normal speed.
  Future<SynthResult> synthesize(
    String text,
    TtsVoice voice, {
    double rate = 1.0,
    AudioFormat format = AudioFormat.wav,
  });

  /// Formats this engine can produce natively.
  Set<AudioFormat> get formats;

  Future<void> dispose() async {}
}
