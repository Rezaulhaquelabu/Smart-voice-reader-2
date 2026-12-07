import 'dart:async';
import 'dart:convert';
import 'dart:io';

import 'package:flutter/services.dart' show rootBundle;
import 'package:path_provider/path_provider.dart';

import 'tts_models.dart';

/// Windows built-in speech (offline), via a long-running Windows PowerShell
/// helper (assets/windows/tts_host.ps1) that uses:
///  * WinRT `Windows.Media.SpeechSynthesis` (OneCore voices, word timings)
///  * `System.Speech` (classic SAPI 5 voices)
///
/// Windows has no Bangla voice; Arabic (Hoda/Naayf) and English voices are
/// installed from Settings > Time & language > Speech > Add voices.
class WindowsSystemEngine extends TtsEngine {
  Process? _proc;
  Completer<void>? _ready;
  final _pending = <int, Completer<Map<String, dynamic>>>{};
  int _nextId = 1;
  List<TtsVoice>? _voices;
  String? _lastError;
  int _counter = 0;

  String? get lastError => _lastError;

  @override
  String get id => EngineIds.system;
  @override
  String get displayName => 'Windows Speech (device)';
  @override
  bool get isOnline => false;
  @override
  Set<AudioFormat> get formats => {AudioFormat.wav};

  static String get _powershell {
    final root = Platform.environment['SystemRoot'] ?? r'C:\Windows';
    final p = '$root\\System32\\WindowsPowerShell\\v1.0\\powershell.exe';
    return File(p).existsSync() ? p : 'powershell.exe';
  }

  Future<void> _start() async {
    if (_ready != null) return _ready!.future;
    final ready = _ready = Completer<void>();
    try {
      final dir = await getApplicationSupportDirectory();
      final script = File('${dir.path}\\tts_host.ps1');
      final content = await rootBundle.loadString('assets/windows/tts_host.ps1');
      // Write with BOM so PowerShell 5.1 reads the script as UTF-8.
      await script.writeAsBytes([0xEF, 0xBB, 0xBF, ...utf8.encode(content)]);
      final proc = _proc = await Process.start(_powershell, [
        '-NoLogo', '-NoProfile', '-NonInteractive',
        '-ExecutionPolicy', 'Bypass', '-File', script.path,
      ]);
      proc.stdout
          .transform(utf8.decoder)
          .transform(const LineSplitter())
          .listen(_onLine, onDone: _onExit);
      proc.stderr.transform(utf8.decoder).listen((e) {
        if (e.trim().isNotEmpty) _lastError = e.trim();
      });
      await ready.future.timeout(const Duration(seconds: 30));
    } catch (e) {
      _lastError = '$e';
      _ready = null;
      _proc?.kill();
      _proc = null;
      if (!ready.isCompleted) {
        ready.future.ignore();
        ready.completeError(TtsException('Windows speech host failed: $e'));
      }
      rethrow;
    }
  }

  void _onLine(String line) {
    final l = line.trim();
    if (!l.startsWith('{')) return;
    Map<String, dynamic> msg;
    try {
      msg = jsonDecode(l) as Map<String, dynamic>;
    } catch (_) {
      return;
    }
    final id = (msg['id'] as num?)?.toInt() ?? 0;
    if (id == 0 && msg['ready'] == true) {
      if (!(_ready?.isCompleted ?? true)) _ready!.complete();
      return;
    }
    final c = _pending.remove(id);
    if (c == null) return;
    if (msg['ok'] == true) {
      c.complete(msg);
    } else {
      c.completeError(TtsException('${msg['error']}'));
    }
  }

  void _onExit() {
    final err = TtsException('Windows speech host exited${_lastError != null ? ': $_lastError' : ''}');
    for (final c in _pending.values) {
      if (!c.isCompleted) c.completeError(err);
    }
    _pending.clear();
    if (!(_ready?.isCompleted ?? true)) {
      _ready!.future.ignore();
      _ready!.completeError(err);
    }
    _ready = null;
    _proc = null;
  }

  Future<Map<String, dynamic>> _call(Map<String, dynamic> req, {Duration timeout = const Duration(seconds: 60)}) async {
    await _start();
    final id = _nextId++;
    final c = Completer<Map<String, dynamic>>();
    _pending[id] = c;
    _proc!.stdin.writeln(jsonEncode({...req, 'id': id}));
    return c.future.timeout(timeout, onTimeout: () {
      _pending.remove(id);
      throw TtsException('Windows speech timed out');
    });
  }

  @override
  Future<bool> isAvailable() async {
    if (!Platform.isWindows) return false;
    try {
      await _start();
      return true;
    } catch (_) {
      return false;
    }
  }

  @override
  Future<List<TtsVoice>> voices({bool refresh = false}) async {
    if (_voices != null && !refresh) return _voices!;
    final res = await _call({'cmd': 'voices'});
    final list = (res['voices'] as List? ?? const []).cast<Map>();
    _voices = [
      for (final v in list)
        TtsVoice(
          engineId: id,
          // Prefix keeps OneCore and SAPI voices with the same name apart.
          id: '${v['engine']}|${v['id']}',
          name: v['engine'] == 'sapi' ? '${v['name']} [SAPI]' : '${v['name']}',
          locale: '${v['locale']}',
          gender: '${v['gender']}',
          quality: v['engine'] == 'sapi' ? 'SAPI 5' : 'OneCore',
        ),
    ];
    return _voices!;
  }

  @override
  Future<SynthResult> synthesize(
    String text,
    TtsVoice voice, {
    double rate = 1.0,
    AudioFormat format = AudioFormat.wav,
  }) async {
    final sep = voice.id.indexOf('|');
    final engine = sep > 0 ? voice.id.substring(0, sep) : 'onecore';
    final vid = sep > 0 ? voice.id.substring(sep + 1) : voice.id;
    final dir = await getTemporaryDirectory();
    final out = File('${dir.path}\\svr_win_${DateTime.now().microsecondsSinceEpoch}_${_counter++}.wav');
    final res = await _call({
      'cmd': 'synth',
      'engine': engine,
      'voice': vid,
      'text_b64': base64Encode(utf8.encode(text)),
      'rate': rate,
      'out': out.path,
    });
    if (!await out.exists()) throw TtsException('Windows speech produced no audio');
    final bytes = await out.readAsBytes();
    await out.delete().catchError((_) => out);
    final marks = <WordMark>[
      for (final m in (res['marks'] as List? ?? const []))
        if (m is List && m.length >= 3)
          WordMark((m[0] as num).toInt(), (m[1] as num).toInt(),
              Duration(milliseconds: (m[2] as num).toInt())),
    ];
    return SynthResult(bytes: bytes, format: AudioFormat.wav, marks: marks);
  }

  /// Converts a WAV file to MP3 with Windows' built-in Media Foundation
  /// encoder (no extra software needed).
  Future<void> wavToMp3(String wavPath, String mp3Path) async {
    await _call({'cmd': 'to_mp3', 'in': wavPath, 'out': mp3Path, 'quality': 'high'},
        timeout: const Duration(minutes: 30));
  }

  @override
  Future<void> dispose() async {
    final p = _proc;
    if (p == null) return;
    try {
      p.stdin.writeln(jsonEncode({'id': -1, 'cmd': 'quit'}));
      await p.exitCode.timeout(const Duration(seconds: 2));
    } catch (_) {
      p.kill();
    }
    _proc = null;
    _ready = null;
  }
}
