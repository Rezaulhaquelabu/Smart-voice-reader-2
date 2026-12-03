import 'package:audioplayers/audioplayers.dart';
import 'package:flutter/material.dart';

import '../app_services.dart';
import '../core/text/lang.dart';
import '../core/tts/tts_models.dart';

const sampleSentences = {
  Lang.bn: 'আমি বাংলায় কথা বলি। এটি একটি ভয়েস পরীক্ষা।',
  Lang.en: 'Hello! This is a voice test for Smart Voice Reader.',
  Lang.ar: 'مَرْحَبًا، هَذَا اخْتِبَارٌ لِلصَّوْتِ.',
};

/// Bottom sheet with engine + voice choice for every language.
class VoicePickerSheet extends StatelessWidget {
  const VoicePickerSheet({super.key});

  @override
  Widget build(BuildContext context) {
    return DraggableScrollableSheet(
      expand: false,
      initialChildSize: 0.75,
      builder: (context, ctl) => ListView(
        controller: ctl,
        padding: const EdgeInsets.all(16),
        children: [
          Text('ভয়েস নির্বাচন (Voice selection)', style: Theme.of(context).textTheme.titleLarge),
          const SizedBox(height: 8),
          for (final l in Lang.values) LanguageVoiceTile(lang: l),
        ],
      ),
    );
  }
}

/// Engine + voice selector for one language, with a preview button.
class LanguageVoiceTile extends StatefulWidget {
  const LanguageVoiceTile({super.key, required this.lang});
  final Lang lang;

  @override
  State<LanguageVoiceTile> createState() => _LanguageVoiceTileState();
}

class _LanguageVoiceTileState extends State<LanguageVoiceTile> {
  Future<List<TtsVoice>>? _voices;
  String? _engineLoaded;
  TtsVoice? _selected;
  bool _previewing = false;
  final _player = AudioPlayer();

  @override
  void dispose() {
    _player.dispose();
    super.dispose();
  }

  void _load(AppServices s, String engineId, {bool refresh = false}) {
    _engineLoaded = engineId;
    _voices = s.hub.voicesFor(engineId, widget.lang, refresh: refresh);
    s.hub.voiceFor(engineId, widget.lang).then((v) {
      if (mounted) setState(() => _selected = v);
    });
  }

  Future<void> _preview(AppServices s) async {
    final v = _selected;
    if (v == null) return;
    setState(() => _previewing = true);
    try {
      final a = await s.hub.synthesizeWith(v.engineId, v, sampleSentences[widget.lang]!);
      await _player.play(DeviceFileSource(a.path));
      await _player.setPlaybackRate(s.settings.speed);
    } catch (e) {
      if (mounted) ScaffoldMessenger.of(context).showSnackBar(SnackBar(content: Text('Preview failed: $e')));
    } finally {
      if (mounted) setState(() => _previewing = false);
    }
  }

  @override
  Widget build(BuildContext context) {
    final s = AppScope.of(context);
    final engineId = s.settings.engineFor(widget.lang);
    if (_engineLoaded != engineId) _load(s, engineId);
    return Card(
      margin: const EdgeInsets.symmetric(vertical: 6),
      child: Padding(
        padding: const EdgeInsets.all(12),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Row(children: [
              Text(widget.lang.nativeName, style: Theme.of(context).textTheme.titleMedium),
              const Spacer(),
              DropdownButton<String>(
                value: engineId,
                underline: const SizedBox(),
                items: [
                  for (final e in s.hub.engines)
                    DropdownMenuItem(value: e.id, child: Text(e.displayName)),
                ],
                onChanged: (v) {
                  if (v == null) return;
                  s.settings.setEngine(widget.lang, v);
                  setState(() => _load(s, v));
                },
              ),
            ]),
            FutureBuilder<List<TtsVoice>>(
              future: _voices,
              builder: (context, snap) {
                if (snap.connectionState != ConnectionState.done) {
                  return const Padding(padding: EdgeInsets.all(8), child: LinearProgressIndicator());
                }
                if (snap.hasError) {
                  return Text('Voices could not be loaded: ${snap.error}', style: TextStyle(color: Theme.of(context).colorScheme.error));
                }
                final voices = snap.data ?? const [];
                if (voices.isEmpty) {
                  return Text(
                    engineId == EngineIds.system
                        ? 'এই ডিভাইসে ${widget.lang.nativeName} ভয়েস নেই। "Voice check" দেখুন।'
                        : 'কোনো ভয়েস নেই — Settings-এ key/region দিন।',
                    style: TextStyle(color: Theme.of(context).colorScheme.error),
                  );
                }
                final value = voices.contains(_selected) ? _selected : null;
                return Row(children: [
                  Expanded(
                    child: DropdownButton<TtsVoice>(
                      isExpanded: true,
                      value: value,
                      hint: const Text('Auto (best voice)'),
                      items: [for (final v in voices) DropdownMenuItem(value: v, child: Text(v.label, overflow: TextOverflow.ellipsis))],
                      onChanged: (v) {
                        s.settings.setVoice(engineId, widget.lang, v?.id);
                        setState(() => _selected = v);
                      },
                    ),
                  ),
                  IconButton(
                    tooltip: 'Refresh voices',
                    icon: const Icon(Icons.refresh),
                    onPressed: () => setState(() => _load(s, engineId, refresh: true)),
                  ),
                  _previewing
                      ? const Padding(padding: EdgeInsets.all(12), child: SizedBox(width: 20, height: 20, child: CircularProgressIndicator(strokeWidth: 2)))
                      : IconButton(tooltip: 'Preview', icon: const Icon(Icons.play_circle), onPressed: _selected == null ? null : () => _preview(s)),
                ]);
              },
            ),
          ],
        ),
      ),
    );
  }
}
