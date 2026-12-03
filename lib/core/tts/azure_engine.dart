import 'dart:async';
import 'dart:convert';
import 'dart:io';

import 'package:http/http.dart' as http;

import 'tts_models.dart';

/// Microsoft Azure AI Speech – neural voices over REST (online).
///
/// Bangla: bn-BD-NabanitaNeural, bn-BD-PradeepNeural, bn-IN-TanishaaNeural,
/// bn-IN-BashkarNeural. Arabic: ar-SA-ZariyahNeural, ar-SA-HamedNeural,
/// ar-EG-SalmaNeural … English: en-US-JennyNeural, en-US-GuyNeural …
/// Needs a Speech resource key + region (free F0 tier available).
class AzureTtsEngine extends TtsEngine {
  AzureTtsEngine({required this.key, required this.region, http.Client? client})
      : _client = client ?? http.Client();

  String key;
  String region;
  final http.Client _client;
  List<TtsVoice>? _voices;

  @override
  String get id => EngineIds.azure;
  @override
  String get displayName => 'Microsoft Azure Neural (online)';
  @override
  bool get isOnline => true;
  @override
  Set<AudioFormat> get formats => {AudioFormat.mp3, AudioFormat.wav};

  String get _host => 'https://${region.trim().toLowerCase()}.tts.speech.microsoft.com';

  @override
  Future<bool> isAvailable() async => key.trim().isNotEmpty && region.trim().isNotEmpty;

  /// Built-in list used when the voice list cannot be fetched.
  static const fallbackVoices = <(String, String, String)>[
    ('bn-BD-NabanitaNeural', 'bn-BD', 'Female'),
    ('bn-BD-PradeepNeural', 'bn-BD', 'Male'),
    ('bn-IN-TanishaaNeural', 'bn-IN', 'Female'),
    ('bn-IN-BashkarNeural', 'bn-IN', 'Male'),
    ('ar-SA-ZariyahNeural', 'ar-SA', 'Female'),
    ('ar-SA-HamedNeural', 'ar-SA', 'Male'),
    ('ar-EG-SalmaNeural', 'ar-EG', 'Female'),
    ('ar-EG-ShakirNeural', 'ar-EG', 'Male'),
    ('en-US-JennyNeural', 'en-US', 'Female'),
    ('en-US-GuyNeural', 'en-US', 'Male'),
    ('en-US-AriaNeural', 'en-US', 'Female'),
    ('en-GB-SoniaNeural', 'en-GB', 'Female'),
  ];

  @override
  Future<List<TtsVoice>> voices({bool refresh = false}) async {
    if (_voices != null && !refresh) return _voices!;
    if (!await isAvailable()) return _fallback();
    try {
      final r = await _client.get(Uri.parse('$_host/cognitiveservices/voices/list'),
          headers: {'Ocp-Apim-Subscription-Key': key.trim()}).timeout(const Duration(seconds: 20));
      if (r.statusCode != 200) {
        throw TtsException('Azure voices: HTTP ${r.statusCode} ${_short(r.body)}');
      }
      final list = (jsonDecode(utf8.decode(r.bodyBytes)) as List).cast<Map>();
      _voices = [
        for (final v in list)
          if (_wanted('${v['Locale']}'))
            TtsVoice(
              engineId: id,
              id: '${v['ShortName']}',
              name: '${v['LocalName'] ?? v['DisplayName']} — ${v['ShortName']}',
              locale: '${v['Locale']}',
              gender: '${v['Gender'] ?? ''}',
              offline: false,
              quality: '${v['VoiceType'] ?? 'Neural'}',
            ),
      ]..sort((a, b) => a.locale.compareTo(b.locale));
      return _voices!;
    } on SocketException {
      return _fallback();
    }
  }

  List<TtsVoice> _fallback() => [
        for (final v in fallbackVoices)
          TtsVoice(engineId: id, id: v.$1, name: v.$1, locale: v.$2, gender: v.$3, offline: false, quality: 'Neural'),
      ];

  static bool _wanted(String locale) {
    final l = locale.toLowerCase();
    return l.startsWith('bn-') || l.startsWith('ar-') || l.startsWith('en-');
  }

  static String escapeXml(String s) => s
      .replaceAll('&', '&amp;')
      .replaceAll('<', '&lt;')
      .replaceAll('>', '&gt;')
      .replaceAll('"', '&quot;')
      .replaceAll("'", '&apos;');

  static String buildSsml(String text, String voice, String locale, double rate) {
    final pct = ((rate - 1.0) * 100).round();
    final rateAttr = pct >= 0 ? '+$pct%' : '$pct%';
    return "<speak version='1.0' xmlns='http://www.w3.org/2001/10/synthesis' xml:lang='$locale'>"
        "<voice name='$voice'><prosody rate='$rateAttr'>${escapeXml(text)}</prosody></voice></speak>";
  }

  @override
  Future<SynthResult> synthesize(
    String text,
    TtsVoice voice, {
    double rate = 1.0,
    AudioFormat format = AudioFormat.mp3,
  }) async {
    if (!await isAvailable()) throw TtsException('Azure key/region not set (Settings)');
    final outFmt = format == AudioFormat.mp3 ? 'audio-24khz-48kbitrate-mono-mp3' : 'riff-24khz-16bit-mono-pcm';
    http.Response r;
    try {
      r = await _client
          .post(Uri.parse('$_host/cognitiveservices/v1'),
              headers: {
                'Ocp-Apim-Subscription-Key': key.trim(),
                'Content-Type': 'application/ssml+xml; charset=utf-8',
                'X-Microsoft-OutputFormat': outFmt,
                'User-Agent': 'SmartVoiceReader',
              },
              body: utf8.encode(buildSsml(text, voice.id, voice.locale, rate)))
          .timeout(const Duration(seconds: 45));
    } on SocketException catch (e) {
      throw TtsException('No internet connection (Azure): ${e.message}', retryable: true);
    } on TimeoutException {
      throw TtsException('Azure TTS timed out', retryable: true);
    }
    if (r.statusCode == 401 || r.statusCode == 403) {
      throw TtsException('Azure rejected the key/region (HTTP ${r.statusCode})');
    }
    if (r.statusCode == 429) throw TtsException('Azure rate limit reached (HTTP 429)', retryable: true);
    if (r.statusCode != 200) {
      throw TtsException('Azure TTS HTTP ${r.statusCode} ${_short(r.body)}', retryable: r.statusCode >= 500);
    }
    return SynthResult(bytes: r.bodyBytes, format: format);
  }

  static String _short(String s) => s.length > 200 ? s.substring(0, 200) : s;
}
