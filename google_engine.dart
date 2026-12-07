import 'dart:async';
import 'dart:convert';
import 'dart:io';

import 'package:http/http.dart' as http;

import 'tts_models.dart';

/// Google Cloud Text-to-Speech over REST with an API key (online).
///
/// Bangla: bn-IN Standard / WaveNet / Chirp3-HD voices. Arabic: ar-XA
/// Standard / WaveNet / Chirp3-HD. English: many en-US/en-GB voices.
class GoogleTtsEngine extends TtsEngine {
  GoogleTtsEngine({required this.apiKey, http.Client? client}) : _client = client ?? http.Client();

  String apiKey;
  final http.Client _client;
  List<TtsVoice>? _voices;

  static const _base = 'https://texttospeech.googleapis.com/v1';

  @override
  String get id => EngineIds.google;
  @override
  String get displayName => 'Google Cloud TTS (online)';
  @override
  bool get isOnline => true;
  @override
  Set<AudioFormat> get formats => {AudioFormat.mp3, AudioFormat.wav};

  @override
  Future<bool> isAvailable() async => apiKey.trim().isNotEmpty;

  static const fallbackVoices = <(String, String, String)>[
    ('bn-IN-Wavenet-A', 'bn-IN', 'FEMALE'),
    ('bn-IN-Wavenet-B', 'bn-IN', 'MALE'),
    ('bn-IN-Standard-A', 'bn-IN', 'FEMALE'),
    ('ar-XA-Wavenet-A', 'ar-XA', 'FEMALE'),
    ('ar-XA-Wavenet-B', 'ar-XA', 'MALE'),
    ('ar-XA-Standard-A', 'ar-XA', 'FEMALE'),
    ('en-US-Wavenet-F', 'en-US', 'FEMALE'),
    ('en-US-Wavenet-D', 'en-US', 'MALE'),
  ];

  @override
  Future<List<TtsVoice>> voices({bool refresh = false}) async {
    if (_voices != null && !refresh) return _voices!;
    if (!await isAvailable()) return _fallback();
    final all = <TtsVoice>[];
    try {
      for (final lc in ['bn', 'ar', 'en']) {
        final r = await _client
            .get(Uri.parse('$_base/voices?languageCode=$lc&key=${Uri.encodeQueryComponent(apiKey.trim())}'))
            .timeout(const Duration(seconds: 20));
        if (r.statusCode != 200) {
          throw TtsException('Google voices: HTTP ${r.statusCode} ${_short(r.body)}');
        }
        final list = ((jsonDecode(utf8.decode(r.bodyBytes)) as Map)['voices'] as List? ?? const []).cast<Map>();
        for (final v in list) {
          final codes = (v['languageCodes'] as List).cast<String>();
          final name = '${v['name']}';
          all.add(TtsVoice(
            engineId: id,
            id: name,
            name: name,
            locale: codes.first,
            gender: '${v['ssmlGender'] ?? ''}',
            offline: false,
            quality: _tier(name),
          ));
        }
      }
    } on SocketException {
      return _fallback();
    } on TimeoutException {
      return _fallback();
    }
    final seen = <String>{};
    _voices = [for (final v in all) if (seen.add(v.id)) v]..sort((a, b) => a.id.compareTo(b.id));
    return _voices!;
  }

  static String _tier(String name) {
    for (final t in ['Chirp3-HD', 'Chirp-HD', 'Studio', 'Neural2', 'Wavenet', 'Standard']) {
      if (name.contains(t)) return t;
    }
    return '';
  }

  List<TtsVoice> _fallback() => [
        for (final v in fallbackVoices)
          TtsVoice(engineId: id, id: v.$1, name: v.$1, locale: v.$2, gender: v.$3, offline: false, quality: _tier(v.$1)),
      ];

  @override
  Future<SynthResult> synthesize(
    String text,
    TtsVoice voice, {
    double rate = 1.0,
    AudioFormat format = AudioFormat.mp3,
  }) async {
    if (!await isAvailable()) throw TtsException('Google API key not set (Settings)');
    final body = {
      'input': {'text': text},
      'voice': {'languageCode': voice.locale, 'name': voice.id},
      'audioConfig': {
        'audioEncoding': format == AudioFormat.mp3 ? 'MP3' : 'LINEAR16',
        'speakingRate': rate.clamp(0.25, 4.0),
        'sampleRateHertz': 24000,
      },
    };
    http.Response r;
    try {
      r = await _client
          .post(Uri.parse('$_base/text:synthesize?key=${Uri.encodeQueryComponent(apiKey.trim())}'),
              headers: {'Content-Type': 'application/json; charset=utf-8'}, body: jsonEncode(body))
          .timeout(const Duration(seconds: 45));
    } on SocketException catch (e) {
      throw TtsException('No internet connection (Google): ${e.message}', retryable: true);
    } on TimeoutException {
      throw TtsException('Google TTS timed out', retryable: true);
    }
    if (r.statusCode == 400 && r.body.contains('API key')) {
      throw TtsException('Google rejected the API key');
    }
    if (r.statusCode == 403) {
      throw TtsException('Google: Text-to-Speech API not enabled for this key (HTTP 403)');
    }
    if (r.statusCode != 200) {
      throw TtsException('Google TTS HTTP ${r.statusCode} ${_short(r.body)}', retryable: r.statusCode >= 500 || r.statusCode == 429);
    }
    final audio = (jsonDecode(utf8.decode(r.bodyBytes)) as Map)['audioContent'] as String?;
    if (audio == null) throw TtsException('Google TTS returned no audio');
    // LINEAR16 responses already include a WAV (RIFF) header.
    return SynthResult(bytes: base64Decode(audio), format: format);
  }

  static String _short(String s) => s.length > 200 ? s.substring(0, 200) : s;
}
