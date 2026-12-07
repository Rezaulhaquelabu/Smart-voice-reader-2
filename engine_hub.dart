import 'dart:async';
import 'dart:convert';
import 'dart:io';
import 'dart:typed_data';

import 'package:path_provider/path_provider.dart';

import '../settings.dart';
import '../text/lang.dart';
import 'android_system_engine.dart';
import 'azure_engine.dart';
import 'bangladeshi_voice_engine.dart';
import 'google_engine.dart';
import 'tts_models.dart';
import 'windows_system_engine.dart';

/// Audio for one segment, stored as a file ready for playback.
class SegmentAudio {
  SegmentAudio({
    required this.path,
    required this.format,
    required this.marks,
    required this.voice,
    this.usedFallback = false,
  });

  final String path;
  final AudioFormat format;
  final List<WordMark> marks;
  final TtsVoice voice;

  /// True when an offline voice replaced the configured online voice.
  final bool usedFallback;
}

class NoVoiceException extends TtsException {
  NoVoiceException(this.lang, String message) : super(message);
  final Lang lang;
}

/// Chooses engine + voice per language, synthesizes with caching and falls
/// back to an offline voice when an online engine is unreachable.
class EngineHub {
  EngineHub(this.settings) {
    system = Platform.isAndroid ? AndroidSystemEngine(enginePackage: settings.androidEngine) : WindowsSystemEngine();
    azure = AzureTtsEngine(key: settings.azureKey, region: settings.azureRegion);
    google = GoogleTtsEngine(apiKey: settings.googleKey);
    bdvoice = BangladeshiVoiceEngine();
    settings.addListener(_syncKeys);
  }

  final AppSettings settings;
  late final TtsEngine system;
  late final AzureTtsEngine azure;
  late final GoogleTtsEngine google;
  late final BangladeshiVoiceEngine bdvoice;

  Directory? _cacheDir;
  final _voiceCache = <String, List<TtsVoice>>{};

  List<TtsEngine> get engines => [system, bdvoice, azure, google];

  /// Engines offered for a language. Bangla uses only the app's own
  /// Bangladeshi voices; English and Arabic use the device/online engines.
  List<TtsEngine> enginesFor(Lang l) => l == Lang.bn ? [bdvoice] : [system, azure, google];

  /// Engine id actually used for [l].
  String engineIdFor(Lang l) => l == Lang.bn ? EngineIds.bdvoice : settings.engineFor(l) == EngineIds.bdvoice ? EngineIds.system : settings.engineFor(l);

  TtsEngine engineById(String id) => switch (id) {
        EngineIds.azure => azure,
        EngineIds.google => google,
        EngineIds.bdvoice => bdvoice,
        _ => system,
      };

  void _syncKeys() {
    if (azure.key != settings.azureKey || azure.region != settings.azureRegion) {
      azure.key = settings.azureKey;
      azure.region = settings.azureRegion;
      _voiceCache.remove(EngineIds.azure);
    }
    if (google.apiKey != settings.googleKey) {
      google.apiKey = settings.googleKey;
      _voiceCache.remove(EngineIds.google);
    }
  }

  void invalidateVoices(String engineId) => _voiceCache.remove(engineId);

  Future<List<TtsVoice>> voicesOf(String engineId, {bool refresh = false}) async {
    if (!refresh && _voiceCache[engineId] != null) return _voiceCache[engineId]!;
    final list = await engineById(engineId).voices(refresh: refresh);
    _voiceCache[engineId] = list;
    return list;
  }

  Future<List<TtsVoice>> voicesFor(String engineId, Lang lang, {bool refresh = false}) async {
    final all = await voicesOf(engineId, refresh: refresh);
    return all.where((v) => lang.matchesLocale(v.locale)).toList();
  }

  /// The voice that will be used for [lang] on [engineId] (stored choice or
  /// best default), or null when the engine has no voice for that language.
  Future<TtsVoice?> voiceFor(String engineId, Lang lang) async {
    List<TtsVoice> candidates;
    try {
      candidates = await voicesFor(engineId, lang);
    } catch (_) {
      return null;
    }
    if (candidates.isEmpty) return null;
    final stored = settings.voiceFor(engineId, lang);
    if (stored != null) {
      for (final v in candidates) {
        if (v.id == stored) return v;
      }
    }
    return _bestDefault(engineId, lang, candidates);
  }

  static const _preferred = {
    EngineIds.bdvoice: {
      Lang.bn: [BangladeshiVoiceEngine.defaultPackId],
    },
    EngineIds.azure: {
      Lang.bn: ['bn-BD-NabanitaNeural', 'bn-BD-PradeepNeural', 'bn-IN-TanishaaNeural'],
      Lang.ar: ['ar-SA-ZariyahNeural', 'ar-SA-HamedNeural', 'ar-EG-SalmaNeural'],
      Lang.en: ['en-US-JennyNeural', 'en-US-AriaNeural', 'en-US-GuyNeural'],
    },
    EngineIds.google: {
      Lang.bn: ['bn-IN-Chirp3-HD-Aoede', 'bn-IN-Wavenet-A', 'bn-IN-Standard-A'],
      Lang.ar: ['ar-XA-Chirp3-HD-Aoede', 'ar-XA-Wavenet-A', 'ar-XA-Standard-A'],
      Lang.en: ['en-US-Chirp3-HD-Aoede', 'en-US-Neural2-F', 'en-US-Wavenet-F'],
    },
  };

  TtsVoice _bestDefault(String engineId, Lang lang, List<TtsVoice> c) {
    final pref = _preferred[engineId]?[lang];
    if (pref != null) {
      for (final p in pref) {
        for (final v in c) {
          if (v.id == p) return v;
        }
      }
    }
    int score(TtsVoice v) {
      var s = 0;
      if (v.installed) s += 1000;
      if (v.offline) s += 500;
      if (v.locale.toLowerCase() == lang.defaultLocale.toLowerCase()) s += 200;
      s += switch (v.quality) {
        'very high' => 50,
        'high' => 40,
        'normal' => 30,
        'OneCore' => 20,
        _ => 0,
      };
      return s;
    }

    final sorted = [...c]..sort((a, b) => score(b) - score(a));
    return sorted.first;
  }

  /// Engine + voice for [lang] following the user's settings.
  Future<(TtsEngine, TtsVoice)> resolve(Lang lang) async {
    final engine = engineById(engineIdFor(lang));
    if (engine.id == EngineIds.bdvoice) {
      final v = await voiceFor(engine.id, lang);
      if (v == null || !await engine.isAvailable()) {
        throw NoVoiceException(lang, 'এই ডিভাইসে বাংলাদেশি বাংলা কণ্ঠ চালানো যাচ্ছে না।');
      }
      if (!v.installed) {
        throw NoVoiceException(lang,
            'বাংলা কণ্ঠটি একবার ডাউনলোড করতে হবে (প্রায় ১১৪ MB): ⋮ → Settings → বাংলা → Download। এরপর ইন্টারনেট ছাড়াই চলবে।');
      }
      return (engine, v);
    }
    if (await engine.isAvailable()) {
      final v = await voiceFor(engine.id, lang);
      if (v != null) return (engine, v);
    }
    if (engine.id != EngineIds.system && settings.fallbackOffline) {
      final v = await voiceFor(EngineIds.system, lang);
      if (v != null) return (system, v);
    }
    throw NoVoiceException(lang, _noVoiceMessage(lang, engine));
  }

  String _noVoiceMessage(Lang lang, TtsEngine engine) {
    if (engine.id == EngineIds.system) {
      if (Platform.isWindows && lang == Lang.bn) {
        return 'Windows-এ কোনো বাংলা ভয়েস নেই। Settings-এ Azure বা Google key দিয়ে বাংলার জন্য Online engine বেছে নিন।';
      }
      if (Platform.isAndroid) {
        return '${lang.nativeName} ভয়েস ইনস্টল নেই। Settings → Voice check → "Install voice data" থেকে Google Speech Services-এ ভাষাটি ডাউনলোড করুন।';
      }
      return '${lang.nativeName} ভয়েস পাওয়া যায়নি। Windows Settings → Time & language → Speech → Add voices থেকে ইনস্টল করুন।';
    }
    return '${engine.displayName}: key/region সেট করা নেই বা ${lang.nativeName} ভয়েস পাওয়া যায়নি।';
  }

  Future<Directory> _cache() async {
    if (_cacheDir != null) return _cacheDir!;
    final t = await getTemporaryDirectory();
    final d = Directory('${t.path}${Platform.pathSeparator}svr_audio_cache');
    await d.create(recursive: true);
    return _cacheDir = d;
  }

  /// Synthesizes [text] in [lang]. Results are cached on disk, so replaying
  /// or seeking back never calls the engine (or the network) again.
  Future<SegmentAudio> synthesize(
    String text,
    Lang lang, {
    double rate = 1.0,
    AudioFormat? format,
  }) async {
    var (engine, voice) = await resolve(lang);
    try {
      return await _synthWith(engine, voice, text, rate, format);
    } on TtsException catch (e) {
      if (engine.isOnline && e.retryable && settings.fallbackOffline) {
        final v = await voiceFor(EngineIds.system, lang);
        if (v != null) {
          final a = await _synthWith(system, v, text, rate, format);
          return SegmentAudio(path: a.path, format: a.format, marks: a.marks, voice: v, usedFallback: true);
        }
      }
      rethrow;
    }
  }

  /// Synthesizes with an explicit engine + voice (voice preview / tests).
  Future<SegmentAudio> synthesizeWith(String engineId, TtsVoice voice, String text, {double rate = 1.0}) =>
      _synthWith(engineById(engineId), voice, text, rate, null);

  Future<SegmentAudio> _synthWith(
      TtsEngine engine, TtsVoice voice, String text, double rate, AudioFormat? format) async {
    final fmt = format != null && engine.formats.contains(format)
        ? format
        : (engine.formats.contains(AudioFormat.mp3) ? AudioFormat.mp3 : AudioFormat.wav);
    final key = _hash('${engine.id}|${voice.id}|${rate.toStringAsFixed(2)}|${fmt.ext}|$text');
    final dir = await _cache();
    final audio = File('${dir.path}${Platform.pathSeparator}$key.${fmt.ext}');
    final meta = File('${dir.path}${Platform.pathSeparator}$key.json');
    if (await audio.exists() && await meta.exists()) {
      final m = (jsonDecode(await meta.readAsString()) as List).cast<List>();
      return SegmentAudio(
        path: audio.path,
        format: fmt,
        voice: voice,
        marks: [for (final x in m) WordMark(x[0] as int, x[1] as int, Duration(milliseconds: x[2] as int))],
      );
    }
    final r = await _withRetry(() => engine.synthesize(text, voice, rate: rate, format: fmt));
    await audio.writeAsBytes(r.bytes, flush: true);
    await meta.writeAsString(jsonEncode([
      for (final m in r.marks) [m.start, m.end, m.time.inMilliseconds]
    ]));
    return SegmentAudio(path: audio.path, format: r.format, marks: r.marks, voice: voice);
  }

  Future<SynthResult> _withRetry(Future<SynthResult> Function() f) async {
    var delay = const Duration(milliseconds: 600);
    for (var attempt = 0;; attempt++) {
      try {
        return await f();
      } on TtsException catch (e) {
        if (!e.retryable || attempt >= 2) rethrow;
        await Future<void>.delayed(delay);
        delay *= 2;
      }
    }
  }

  /// Raw bytes for export (cached as well).
  Future<(Uint8List, AudioFormat, TtsVoice)> synthesizeBytes(
      String text, Lang lang, {double rate = 1.0, AudioFormat? format}) async {
    final a = await synthesize(text, lang, rate: rate, format: format);
    return (await File(a.path).readAsBytes(), a.format, a.voice);
  }

  Future<void> clearCache() async {
    final d = await _cache();
    if (await d.exists()) {
      await for (final f in d.list()) {
        await f.delete(recursive: true).catchError((_) => f);
      }
    }
  }

  /// 64-bit FNV-1a over UTF-8, as hex (cache file names).
  static String _hash(String s) {
    var h = BigInt.parse('cbf29ce484222325', radix: 16);
    final prime = BigInt.parse('100000001b3', radix: 16);
    final mask = (BigInt.one << 64) - BigInt.one;
    for (final b in utf8.encode(s)) {
      h = ((h ^ BigInt.from(b)) * prime) & mask;
    }
    return h.toRadixString(16).padLeft(16, '0');
  }

  Future<void> dispose() async {
    settings.removeListener(_syncKeys);
    for (final e in engines) {
      await e.dispose();
    }
  }
}
