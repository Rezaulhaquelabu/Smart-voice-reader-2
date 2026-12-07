import 'dart:async';
import 'dart:io';
import 'dart:isolate';
import 'dart:typed_data';

import 'package:flutter/services.dart' show rootBundle;
import 'package:http/http.dart' as http;
import 'package:path_provider/path_provider.dart';
import 'package:sherpa_onnx/sherpa_onnx.dart' as sherpa;

import '../audio/wav.dart';
import '../text/bangla_numbers.dart';
import 'tts_models.dart';

/// An offline Bangla voice that runs inside the app (sherpa-onnx, VITS).
class BanglaVoicePack {
  const BanglaVoicePack({
    required this.id,
    required this.name,
    required this.gender,
    required this.url,
    required this.bytes,
    required this.credit,
  });

  final String id;
  final String name;
  final String gender;

  /// Where the model is downloaded from (once; afterwards it works offline).
  final String url;

  /// Exact file size, used to check the download.
  final int bytes;
  final String credit;
}

/// Bangladeshi Bangla voices, played offline on Android and Windows.
class BangladeshiVoiceEngine extends TtsEngine {
  static const packs = <BanglaVoicePack>[
    BanglaVoicePack(
      id: 'eleven_new',
      name: 'বাংলাদেশি পুরুষ কণ্ঠ (সংবাদ-পাঠক)',
      gender: 'Male',
      url: 'https://huggingface.co/demoqqq/banglatts-eleven-new/resolve/main/model.onnx',
      bytes: 114160150,
      credit: 'Voice: "BanglaTTS Eleven-New" by demoqqq (Hugging Face), VITS fine-tuned from the EMTIAZZ Bangladeshi Bangla base.',
    ),
    BanglaVoicePack(
      id: 'bd_female',
      name: 'বাংলাদেশি মহিলা কণ্ঠ (প্রমিত)',
      gender: 'Female',
      url: 'https://github.com/Rezaulhaquelabu/Smart-voice-reader-2/releases/download/voices/bd_female.onnx',
      bytes: 114188110,
      credit: 'Voice: "bangladeshi-bangla-tts-vits" by EMTIAZZ (Hugging Face, Apache-2.0), converted to ONNX for this app.',
    ),
  ];

  static const defaultPackId = 'eleven_new';
  static const _tokensAsset = 'assets/voices/bn_vits_tokens.txt';

  _Worker? _worker;
  String? _workerPack;
  int _counter = 0;

  @override
  String get id => EngineIds.bdvoice;
  @override
  String get displayName => 'বাংলাদেশি কণ্ঠ (অফলাইন)';
  @override
  bool get isOnline => false;
  @override
  Set<AudioFormat> get formats => {AudioFormat.wav};

  @override
  Future<bool> isAvailable() async => Platform.isAndroid || Platform.isWindows;

  static Future<Directory> _dir(String packId) async {
    final base = await getApplicationSupportDirectory();
    final d = Directory('${base.path}${Platform.pathSeparator}voices${Platform.pathSeparator}$packId');
    await d.create(recursive: true);
    return d;
  }

  static Future<File> modelFile(String packId) async =>
      File('${(await _dir(packId)).path}${Platform.pathSeparator}model.onnx');

  static BanglaVoicePack pack(String id) => packs.firstWhere((p) => p.id == id, orElse: () => packs.first);

  static Future<bool> isInstalled(String packId) async {
    final f = await modelFile(packId);
    return await f.exists() && await f.length() == pack(packId).bytes;
  }

  @override
  Future<List<TtsVoice>> voices({bool refresh = false}) async {
    return [
      for (final p in packs)
        TtsVoice(
          engineId: id,
          id: p.id,
          name: p.name,
          locale: 'bn-BD',
          gender: p.gender,
          offline: true,
          installed: await isInstalled(p.id),
          quality: 'VITS',
        ),
    ];
  }

  /// Downloads a voice once. [onProgress] gets 0..1.
  static Future<void> download(String packId, {void Function(double)? onProgress, bool Function()? cancelled}) async {
    final p = pack(packId);
    final target = await modelFile(packId);
    final part = File('${target.path}.part');
    final client = http.Client();
    try {
      final res = await client.send(http.Request('GET', Uri.parse(p.url))).timeout(const Duration(seconds: 60));
      if (res.statusCode != 200) throw TtsException('Download failed (HTTP ${res.statusCode})');
      final sink = part.openWrite();
      var got = 0;
      try {
        await for (final chunk in res.stream) {
          if (cancelled?.call() ?? false) throw TtsException('Cancelled');
          sink.add(chunk);
          got += chunk.length;
          onProgress?.call(got / p.bytes);
        }
      } finally {
        await sink.close();
      }
      if (await part.length() != p.bytes) {
        await part.delete();
        throw TtsException('Downloaded file is incomplete or has changed. Please try again.');
      }
      if (await target.exists()) await target.delete();
      await part.rename(target.path);
    } on SocketException catch (e) {
      throw TtsException('No internet: ${e.message}');
    } finally {
      client.close();
      if (await part.exists()) await part.delete().catchError((_) => part);
    }
  }

  /// Uses a model.onnx the user already downloaded (e.g. from a browser).
  static Future<void> importFile(String packId, String path) async {
    final src = File(path);
    if (await src.length() != pack(packId).bytes) {
      throw TtsException('This is not the expected model file (size ${await src.length()} bytes, '
          'expected ${pack(packId).bytes}).');
    }
    await src.copy((await modelFile(packId)).path);
  }

  static Future<void> remove(String packId) async {
    final f = await modelFile(packId);
    if (await f.exists()) await f.delete();
  }

  Future<String> _tokensPath() async {
    final f = File('${(await _dir('_shared')).path}${Platform.pathSeparator}tokens.txt');
    final data = await rootBundle.load(_tokensAsset);
    final bytes = data.buffer.asUint8List(data.offsetInBytes, data.lengthInBytes);
    if (!await f.exists() || await f.length() != bytes.length) await f.writeAsBytes(bytes, flush: true);
    return f.path;
  }

  Future<_Worker> _workerFor(String packId) async {
    if (_worker != null && _workerPack == packId) return _worker!;
    _worker?.close();
    _worker = null;
    final model = await modelFile(packId);
    final threads = Platform.numberOfProcessors >= 4 ? 4 : 2;
    _worker = await _Worker.spawn(model.path, await _tokensPath(), threads);
    _workerPack = packId;
    return _worker!;
  }

  /// Prepares text for the letter-based Bangla model.
  static String normalize(String text) {
    var t = BanglaNumbers.expand(text);
    t = t
        .replaceAll('‍', '') // ZWJ is not in the voice's alphabet
        .replaceAll(RegExp(r'[“”"]'), '')
        .replaceAll(RegExp(r'[;:]'), ',')
        .replaceAll('…', '.')
        .replaceAll(RegExp(r'\s+'), ' ')
        .trim();
    return t;
  }

  @override
  Future<SynthResult> synthesize(
    String text,
    TtsVoice voice, {
    double rate = 1.0,
    AudioFormat format = AudioFormat.wav,
  }) async {
    if (!await isInstalled(voice.id)) {
      throw TtsException('বাংলা কণ্ঠটি এখনো ডাউনলোড হয়নি: Settings → বাংলা → Download');
    }
    final worker = await _workerFor(voice.id);
    final dir = await getTemporaryDirectory();
    final out = '${dir.path}${Platform.pathSeparator}svr_bd_${DateTime.now().microsecondsSinceEpoch}_${_counter++}.wav';
    await worker.generate(normalize(text), rate, out);
    final f = File(out);
    final bytes = await f.readAsBytes();
    await f.delete().catchError((_) => f);
    return SynthResult(bytes: bytes, format: AudioFormat.wav);
  }

  @override
  Future<void> dispose() async {
    _worker?.close();
    _worker = null;
  }
}

/// Runs sherpa-onnx in a background isolate so the UI never freezes.
class _Worker {
  _Worker._(this._isolate, this._send, this._responses);

  final Isolate _isolate;
  final SendPort _send;
  final Stream<dynamic> _responses;
  int _next = 0;

  static Future<_Worker> spawn(String model, String tokens, int threads) async {
    final rp = ReceivePort();
    final iso = await Isolate.spawn(_main, [rp.sendPort, model, tokens, threads]);
    final stream = rp.asBroadcastStream();
    final first = await stream.first;
    if (first is String) {
      iso.kill();
      throw TtsException('Bangla voice failed to start: $first');
    }
    return _Worker._(iso, first as SendPort, stream);
  }

  Future<void> generate(String text, double speed, String outPath) async {
    final id = _next++;
    final reply = _responses.firstWhere((m) => m is List && m[0] == id);
    _send.send([id, text, speed, outPath]);
    final r = await reply.timeout(const Duration(minutes: 3)) as List;
    if (r[1] != true) throw TtsException('Bangla voice: ${r[2]}');
  }

  void close() => _isolate.kill(priority: Isolate.immediate);

  static void _main(List<dynamic> args) {
    final out = args[0] as SendPort;
    sherpa.OfflineTts tts;
    try {
      sherpa.initBindings();
      tts = sherpa.OfflineTts(sherpa.OfflineTtsConfig(
        model: sherpa.OfflineTtsModelConfig(
          vits: sherpa.OfflineTtsVitsModelConfig(model: args[1] as String, tokens: args[2] as String),
          numThreads: args[3] as int,
        ),
      ));
    } catch (e) {
      out.send('$e');
      return;
    }
    final rp = ReceivePort();
    out.send(rp.sendPort);
    rp.listen((msg) {
      final m = msg as List;
      try {
        final audio = tts.generate(text: m[1] as String, sid: 0, speed: (m[2] as num).toDouble());
        if (audio.samples.isEmpty) throw Exception('empty audio');
        final pcm = Int16List(audio.samples.length);
        for (var i = 0; i < pcm.length; i++) {
          pcm[i] = (audio.samples[i].clamp(-1.0, 1.0) * 32767).round();
        }
        File(m[3] as String).writeAsBytesSync(Wav.encode(PcmAudio(pcm, audio.sampleRate)));
        out.send([m[0], true, null]);
      } catch (e) {
        out.send([m[0], false, '$e']);
      }
    });
  }
}
