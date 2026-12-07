import 'dart:io';

import 'package:flutter/material.dart';
import 'package:shared_preferences/shared_preferences.dart';

import 'text/lang.dart';
import 'tts/tts_models.dart';

enum OcrMode { auto, offline, online, off }

/// All user settings, persisted with shared_preferences.
class AppSettings extends ChangeNotifier {
  AppSettings._(this._p);

  static Future<AppSettings> load() async =>
      AppSettings._(await SharedPreferences.getInstance());

  final SharedPreferences _p;

  // ---- reading
  double get speed => _p.getDouble('speed') ?? 1.0;
  set speed(double v) => _set('speed', v.clamp(0.5, 2.5));

  /// Switch voice automatically when the language changes mid-text.
  bool get autoLanguage => _p.getBool('autoLanguage') ?? true;
  set autoLanguage(bool v) => _set('autoLanguage', v);

  /// Language used for everything when [autoLanguage] is off.
  Lang get fixedLang => Lang.fromCode(_p.getString('fixedLang') ?? 'bn');
  set fixedLang(Lang v) => _set('fixedLang', v.code);

  /// Use an offline voice when the chosen online voice fails (no internet).
  bool get fallbackOffline => _p.getBool('fallbackOffline') ?? true;
  set fallbackOffline(bool v) => _set('fallbackOffline', v);

  /// Keep the screen on while reading aloud.
  bool get keepScreenOn => _p.getBool('keepScreenOn') ?? true;
  set keepScreenOn(bool v) => _set('keepScreenOn', v);

  double get fontSize => _p.getDouble('fontSize') ?? 19;
  set fontSize(double v) => _set('fontSize', v.clamp(12, 40));

  ThemeMode get themeMode => ThemeMode.values[_p.getInt('theme') ?? 0];
  set themeMode(ThemeMode v) => _set('theme', v.index);

  // ---- engines & voices
  String engineFor(Lang l) => _p.getString('engine.${l.code}') ?? _defaultEngine(l);
  void setEngine(Lang l, String engineId) => _set('engine.${l.code}', engineId);

  String _defaultEngine(Lang l) {
    // Windows has no Bangla voice of its own: use an online engine when a
    // key is configured.
    if (Platform.isWindows && l == Lang.bn) {
      if (azureKey.isNotEmpty) return EngineIds.azure;
      if (googleKey.isNotEmpty) return EngineIds.google;
    }
    return EngineIds.system;
  }

  String? voiceFor(String engineId, Lang l) => _p.getString('voice.$engineId.${l.code}');
  void setVoice(String engineId, Lang l, String? voiceId) {
    if (voiceId == null) {
      _p.remove('voice.$engineId.${l.code}');
      notifyListeners();
    } else {
      _set('voice.$engineId.${l.code}', voiceId);
    }
  }

  String get androidEngine => _p.getString('androidEngine') ?? '';
  set androidEngine(String v) => _set('androidEngine', v);

  // ---- online keys
  String get azureKey => _p.getString('azureKey') ?? '';
  set azureKey(String v) => _set('azureKey', v.trim());
  String get azureRegion => _p.getString('azureRegion') ?? 'eastus';
  set azureRegion(String v) => _set('azureRegion', v.trim());
  String get googleKey => _p.getString('googleKey') ?? '';
  set googleKey(String v) => _set('googleKey', v.trim());

  // ---- OCR
  OcrMode get ocrMode => OcrMode.values[_p.getInt('ocrMode') ?? 0];
  set ocrMode(OcrMode v) => _set('ocrMode', v.index);

  /// Tesseract model set: "fast" (small) or "best" (more accurate).
  String get tessModel => _p.getString('tessModel') ?? 'best';
  set tessModel(String v) => _set('tessModel', v);

  /// Path to tesseract.exe on Windows (empty = auto detect).
  String get tesseractPath => _p.getString('tesseractPath') ?? '';
  set tesseractPath(String v) => _set('tesseractPath', v.trim());

  /// Pages with fewer text characters than this are treated as scanned.
  int get scannedThreshold => _p.getInt('scannedThreshold') ?? 25;

  // ---- export
  AudioFormat get exportFormat => AudioFormat.values[_p.getInt('exportFormat') ?? 0];
  set exportFormat(AudioFormat v) => _set('exportFormat', v.index);

  int get sentencePauseMs => _p.getInt('sentencePauseMs') ?? 250;
  set sentencePauseMs(int v) => _set('sentencePauseMs', v.clamp(0, 2000));

  // ---- last position per document
  int lastSegment(String docKey) => _p.getInt('pos.$docKey') ?? 0;
  void saveLastSegment(String docKey, int seg) => _p.setInt('pos.$docKey', seg);

  List<String> get recentFiles => _p.getStringList('recent') ?? const [];
  void addRecent(String path) {
    final l = [path, ...recentFiles.where((e) => e != path)].take(12).toList();
    _p.setStringList('recent', l);
    notifyListeners();
  }

  void _set(String k, Object v) {
    switch (v) {
      case final double d:
        _p.setDouble(k, d);
      case final int i:
        _p.setInt(k, i);
      case final bool b:
        _p.setBool(k, b);
      case final String s:
        _p.setString(k, s);
    }
    notifyListeners();
  }

}
