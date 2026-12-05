import 'dart:async';

import 'package:audioplayers/audioplayers.dart';
import 'package:flutter/foundation.dart';

import '../core/document.dart';
import '../core/screen_awake.dart';
import '../core/settings.dart';
import '../core/text/lang.dart';
import '../core/text/language_segmenter.dart';
import '../core/text/word_estimator.dart';
import '../core/tts/engine_hub.dart';
import '../core/tts/tts_models.dart';

enum PlaybackState { idle, loading, playing, paused }

/// Drives reading: fetches audio per segment (with prefetch), plays it,
/// tracks the current sentence/word for highlighting, and handles
/// play / pause / resume / stop / skip / speed.
class ReaderController extends ChangeNotifier {
  ReaderController(this.hub, this.settings) {
    _player.setReleaseMode(ReleaseMode.stop);
    _subs.add(_player.onPlayerComplete.listen((_) {
      final c = _segmentDone;
      if (c != null && !c.isCompleted) c.complete();
    }));
    _subs.add(_player.onPositionChanged.listen(_onPosition));
    _lastSpeed = settings.speed;
    settings.addListener(_onSettings);
  }

  final EngineHub hub;
  final AppSettings settings;
  final AudioPlayer _player = AudioPlayer();
  final _subs = <StreamSubscription>[];

  ReaderDocument? _doc;
  ReaderDocument? get document => _doc;

  PlaybackState _state = PlaybackState.idle;
  PlaybackState get state => _state;

  int _index = 0;
  int get currentIndex => _index;
  TextSegment? get currentSegment =>
      (_doc != null && _index >= 0 && _index < _doc!.segments.length) ? _doc!.segments[_index] : null;

  /// Highlighted word as (start, end) offsets inside the current paragraph.
  (int, int)? _word;
  (int, int)? get currentWord => _word;

  /// Voice that is speaking the current segment.
  TtsVoice? _voice;
  TtsVoice? get currentVoice => _voice;

  /// Messages for the UI (missing voices, network errors, fallbacks).
  final _messages = StreamController<String>.broadcast();
  Stream<String> get messages => _messages.stream;

  int _session = 0;
  Completer<void>? _segmentDone;
  final _prefetch = <int, Future<SegmentAudio>>{};
  SegmentAudio? _audio;
  SpeechText? _speech;
  Duration? _duration;
  final _warnedLangs = <Lang>{};
  double _lastSpeed = 1.0;

  /// For PDFs: show the original pages (true) or the extracted text (false).
  bool _pdfView = true;
  bool get pdfView => _pdfView;
  set pdfView(bool v) {
    if (v == _pdfView) return;
    _pdfView = v;
    notifyListeners();
  }

  bool get isActive => _state == PlaybackState.playing || _state == PlaybackState.loading;

  void open(ReaderDocument doc) {
    stop();
    _doc = doc;
    _prefetch.clear();
    _warnedLangs.clear();
    final key = _docKey(doc);
    final saved = settings.lastSegment(key);
    _index = saved < doc.segments.length ? saved : 0;
    _word = null;
    notifyListeners();
  }

  static String _docKey(ReaderDocument d) => '${d.sourcePath ?? d.title}#${d.characterCount}';

  /// Language used to read [s] (fixed language when auto-switch is off).
  Lang langFor(TextSegment s) => settings.autoLanguage ? s.lang : settings.fixedLang;

  Future<void> play([int? from]) async {
    final doc = _doc;
    if (doc == null || doc.segments.isEmpty) return;
    if (_state == PlaybackState.paused && from == null) return resume();
    final session = ++_session;
    await _player.stop();
    _index = (from ?? _index).clamp(0, doc.segments.length - 1);
    _setState(PlaybackState.loading);

    while (session == _session && _index < doc.segments.length) {
      final seg = doc.segments[_index];
      SegmentAudio audio;
      try {
        audio = await _audioFor(_index);
      } on NoVoiceException catch (e) {
        if (_warnedLangs.add(e.lang)) _messages.add(e.message);
        if (session != _session) return;
        _index++;
        continue;
      } on TtsException catch (e) {
        if (session != _session) return;
        _messages.add(e.message);
        _setState(PlaybackState.idle);
        return;
      } catch (e) {
        if (session != _session) return;
        _messages.add('Error: $e');
        _setState(PlaybackState.idle);
        return;
      }
      if (session != _session) return;
      if (audio.usedFallback && _warnedLangs.add(langFor(seg))) {
        _messages.add('Online voice unavailable — using offline ${audio.voice.name} for ${langFor(seg).nativeName}.');
      }

      // Prefetch the next two segments while this one plays.
      for (var k = 1; k <= 2; k++) {
        if (_index + k < doc.segments.length) _audioFor(_index + k).ignore();
      }

      _audio = audio;
      _voice = audio.voice;
      _speech = SpeechText.build(seg.text, langFor(seg));
      _duration = null;
      _word = null;
      final done = _segmentDone = Completer<void>();
      try {
        await _player.play(DeviceFileSource(audio.path));
        await _player.setPlaybackRate(settings.speed);
      } catch (e) {
        _messages.add('Audio playback failed: $e');
        _setState(PlaybackState.idle);
        return;
      }
      _setState(PlaybackState.playing);
      settings.saveLastSegment(_docKey(doc), _index);
      _player.getDuration().then((d) => _duration = d);

      await done.future;
      if (session != _session) return;
      _prefetch.remove(_index);
      _index++;
      notifyListeners();
    }
    if (session == _session) {
      _index = 0;
      _word = null;
      settings.saveLastSegment(_docKey(doc), 0);
      _setState(PlaybackState.idle);
    }
  }

  Future<SegmentAudio> _audioFor(int i) {
    final seg = _doc!.segments[i];
    final lang = langFor(seg);
    return _prefetch.putIfAbsent(i, () {
      final f = hub.synthesize(SpeechText.prepare(seg.text, lang), lang);
      // A failed prefetch must not stay cached (so it can be retried).
      f.then<void>((_) {}, onError: (Object _) {
        _prefetch.remove(i);
      });
      return f;
    });
  }

  Future<void> pause() async {
    if (_state != PlaybackState.playing) return;
    await _player.pause();
    _setState(PlaybackState.paused);
  }

  Future<void> resume() async {
    if (_state != PlaybackState.paused) return;
    await _player.resume();
    await _player.setPlaybackRate(settings.speed);
    _setState(PlaybackState.playing);
  }

  Future<void> togglePlay() async {
    switch (_state) {
      case PlaybackState.playing:
        await pause();
      case PlaybackState.loading:
        await stop();
      case PlaybackState.paused:
        await resume();
      case PlaybackState.idle:
        await play();
    }
  }

  Future<void> stop() async {
    _session++;
    final c = _segmentDone;
    if (c != null && !c.isCompleted) c.complete();
    await _player.stop();
    _word = null;
    _setState(PlaybackState.idle);
  }

  Future<void> next() => _jump(1);
  Future<void> previous() => _jump(-1);

  Future<void> _jump(int delta) async {
    final doc = _doc;
    if (doc == null) return;
    final target = (_index + delta).clamp(0, doc.segments.length - 1);
    if (_state == PlaybackState.idle || _state == PlaybackState.paused) {
      await stop();
      _index = target;
      notifyListeners();
      return;
    }
    unawaited(play(target));
  }

  /// Starts reading from the beginning of [paragraph].
  Future<void> playFromParagraph(int paragraph) async {
    final s = _doc?.segmentForParagraph(paragraph) ?? -1;
    if (s >= 0) await play(s);
  }

  void _onSettings() {
    _updateScreen();
    if (settings.speed != _lastSpeed) {
      _lastSpeed = settings.speed;
      if (_state == PlaybackState.playing) _player.setPlaybackRate(settings.speed);
    }
  }

  // ------------------------------------------------------------ highlighting

  void _onPosition(Duration pos) {
    final seg = currentSegment;
    final audio = _audio;
    final speech = _speech;
    if (seg == null || audio == null || speech == null || _state != PlaybackState.playing) return;
    (int, int)? range;
    if (audio.marks.isNotEmpty) {
      WordMark? m;
      for (final x in audio.marks) {
        if (x.time <= pos) {
          m = x;
        } else {
          break;
        }
      }
      m ??= audio.marks.first;
      range = (speech.toSource(m.start), speech.toSource(m.end - 1) + 1);
    } else if (_duration != null && _duration!.inMilliseconds > 0) {
      range = WordEstimator.estimate(speech, pos.inMilliseconds / _duration!.inMilliseconds);
    }
    if (range == null) return;
    final r = (seg.start + range.$1, seg.start + range.$2.clamp(range.$1, seg.text.length));
    if (r != _word) {
      _word = r;
      notifyListeners();
    }
  }

  void _setState(PlaybackState s) {
    _state = s;
    _updateScreen();
    notifyListeners();
  }

  void _updateScreen() {
    final reading = _state == PlaybackState.playing || _state == PlaybackState.loading;
    ScreenAwake.set(reading && settings.keepScreenOn);
  }

  @override
  void dispose() {
    _session++;
    ScreenAwake.set(false);
    settings.removeListener(_onSettings);
    for (final s in _subs) {
      s.cancel();
    }
    _player.dispose();
    _messages.close();
    super.dispose();
  }

}
