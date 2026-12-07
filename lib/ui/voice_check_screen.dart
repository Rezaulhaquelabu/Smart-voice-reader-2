import 'dart:io';

import 'package:audioplayers/audioplayers.dart';
import 'package:flutter/material.dart';

import '../app_services.dart';
import '../core/text/lang.dart';
import '../core/tts/android_system_engine.dart';
import '../core/tts/tts_models.dart';
import 'voice_picker.dart';

class _Row {
  _Row(this.lang, this.engine, this.available, this.total, this.offline, this.notInstalled, this.note);
  final Lang lang;
  final TtsEngine engine;
  final bool available;
  final int total;
  final int offline;
  final int notInstalled;
  final String note;
}

/// Verifies, on this device, which voices exist for each language and
/// whether they work offline; can play a test sentence through the same
/// routing the reader uses.
class VoiceCheckScreen extends StatefulWidget {
  const VoiceCheckScreen({super.key});

  @override
  State<VoiceCheckScreen> createState() => _VoiceCheckScreenState();
}

class _VoiceCheckScreenState extends State<VoiceCheckScreen> {
  late Future<List<_Row>> _rows;
  final _player = AudioPlayer();
  final _testResult = <Lang, String>{};
  bool _started = false;
  String _ocrStatus = '';

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    if (!_started) {
      _started = true;
      _rows = _check(refresh: false);
    }
  }

  @override
  void dispose() {
    _player.dispose();
    super.dispose();
  }

  Future<List<_Row>> _check({required bool refresh}) async {
    final s = AppScope.of(context);
    final out = <_Row>[];
    for (final e in s.hub.engines) {
      final avail = await e.isAvailable();
      List<TtsVoice> voices = const [];
      String note = '';
      if (avail) {
        try {
          voices = await s.hub.voicesOf(e.id, refresh: refresh);
        } catch (err) {
          note = '$err';
        }
      } else {
        note = e.isOnline ? 'key not set' : 'engine not available';
      }
      for (final l in Lang.values) {
        if (!s.hub.enginesFor(l).contains(e)) continue;
        final vs = voices.where((v) => l.matchesLocale(v.locale)).toList();
        var n = note;
        if (e is AndroidSystemEngine && avail) {
          final code = await e.languageStatus(l.defaultLocale);
          n = switch (code) {
            >= 0 => 'language OK',
            -1 => 'data missing — install',
            _ => 'not supported by this engine',
          };
        }
        out.add(_Row(l, e, avail, vs.length, vs.where((v) => v.offline && v.installed).length,
            vs.where((v) => !v.installed).length, n));
      }
    }
    _ocrStatus = await s.ocr.status();
    return out;
  }

  Future<void> _test(Lang l) async {
    final s = AppScope.of(context);
    setState(() => _testResult[l] = '…');
    try {
      final a = await s.hub.synthesize(sampleSentences[l]!, l);
      await _player.play(DeviceFileSource(a.path));
      setState(() => _testResult[l] = '✔ ${a.voice.name} (${a.voice.offline ? 'offline' : 'online'})${a.usedFallback ? ' [fallback]' : ''}');
    } catch (e) {
      setState(() => _testResult[l] = '✘ $e');
    }
  }

  @override
  Widget build(BuildContext context) {
    final s = AppScope.of(context);
    final sys = s.hub.system;
    return Scaffold(
      appBar: AppBar(
        title: const Text('Voice check'),
        actions: [
          IconButton(
            tooltip: 'Re-check',
            icon: const Icon(Icons.refresh),
            onPressed: () => setState(() => _rows = _check(refresh: true)),
          ),
        ],
      ),
      body: FutureBuilder<List<_Row>>(
        future: _rows,
        builder: (context, snap) {
          if (!snap.hasData) return const Center(child: CircularProgressIndicator());
          final rows = snap.data!;
          return ListView(
            padding: const EdgeInsets.all(16),
            children: [
              Text('এই ডিভাইসে পাওয়া ভয়েস', style: Theme.of(context).textTheme.titleLarge),
              const SizedBox(height: 8),
              SingleChildScrollView(
                scrollDirection: Axis.horizontal,
                child: DataTable(
                  columns: const [
                    DataColumn(label: Text('Language')),
                    DataColumn(label: Text('Engine')),
                    DataColumn(label: Text('Voices')),
                    DataColumn(label: Text('Offline ready')),
                    DataColumn(label: Text('Note')),
                  ],
                  rows: [
                    for (final r in rows)
                      DataRow(cells: [
                        DataCell(Text(r.lang.nativeName)),
                        DataCell(Text(r.engine.displayName)),
                        DataCell(Text(r.available ? '${r.total}' : '—')),
                        DataCell(Text(r.engine.isOnline
                            ? 'online only'
                            : r.offline > 0
                                ? '✔ ${r.offline}${r.notInstalled > 0 ? ' (+${r.notInstalled} to download)' : ''}'
                                : '✘')),
                        DataCell(Text(r.note)),
                      ]),
                  ],
                ),
              ),
              const SizedBox(height: 16),
              Text('পরীক্ষা (বর্তমান সেটিংস অনুযায়ী)', style: Theme.of(context).textTheme.titleMedium),
              for (final l in Lang.values)
                ListTile(
                  leading: IconButton.filledTonal(icon: const Icon(Icons.volume_up), onPressed: () => _test(l)),
                  title: Text(sampleSentences[l]!, textDirection: l.isRtl ? TextDirection.rtl : TextDirection.ltr),
                  subtitle: Text(_testResult[l] ?? '${l.nativeName}: ${s.hub.engineById(s.hub.engineIdFor(l)).displayName}'),
                ),
              const Divider(height: 32),
              if (sys is AndroidSystemEngine) ...[
                Text('Android', style: Theme.of(context).textTheme.titleMedium),
                const Text(
                    'বাংলা: Settings → বাংলা থেকে বাংলাদেশি কণ্ঠ একবার Download করুন। '
                    'আরবি অফলাইনে পড়তে "Speech Services by Google" অ্যাপে আরবি ডাউনলোড করুন। '
                    'ডাউনলোডের পর এখানে Re-check চাপুন।'),
                const SizedBox(height: 8),
                Wrap(spacing: 8, runSpacing: 8, children: [
                  FilledButton.tonal(onPressed: sys.openInstallVoiceData, child: const Text('Install voice data')),
                  OutlinedButton(onPressed: sys.openTtsSettings, child: const Text('Android TTS settings')),
                ]),
              ],
              if (Platform.isWindows) ...[
                Text('Windows', style: Theme.of(context).textTheme.titleMedium),
                const Text(
                    '• English ভয়েস Windows-এ আগে থেকেই থাকে।\n'
                    '• আরবি: Settings → Time & language → Speech → Add voices → Arabic (Hoda / Naayf)।\n'
                    '• বাংলা: Settings → বাংলা থেকে বাংলাদেশি কণ্ঠ একবার Download করুন, এরপর অফলাইনে চলবে।'),
              ],
              const Divider(height: 32),
              Text('OCR', style: Theme.of(context).textTheme.titleMedium),
              Text(_ocrStatus),
            ],
          );
        },
      ),
    );
  }
}
