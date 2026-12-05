import 'dart:io';

import 'package:file_picker/file_picker.dart';
import 'package:flutter/material.dart';

import '../app_services.dart';
import '../core/ocr/ocr_service.dart';
import '../core/settings.dart';
import '../core/text/lang.dart';
import '../core/tts/android_system_engine.dart';
import '../core/tts/tts_models.dart';
import 'voice_picker.dart';

class SettingsScreen extends StatelessWidget {
  const SettingsScreen({super.key});

  @override
  Widget build(BuildContext context) {
    final s = AppScope.of(context);
    final st = s.settings;
    return Scaffold(
      appBar: AppBar(title: const Text('Settings')),
      body: ListenableBuilder(
        listenable: st,
        builder: (context, _) => ListView(
          padding: const EdgeInsets.all(16),
          children: [
            _h(context, 'ভয়েস ও ইঞ্জিন (প্রতিটি ভাষার জন্য)'),
            for (final l in Lang.values) LanguageVoiceTile(lang: l),
            SwitchListTile(
              title: const Text('ভাষা অনুযায়ী স্বয়ংক্রিয় ভয়েস পরিবর্তন'),
              subtitle: const Text('বাংলা/English/العربية মিশ্র লেখায় প্রতিটি অংশ নিজের ভাষার ভয়েসে পড়বে'),
              value: st.autoLanguage,
              onChanged: (v) => st.autoLanguage = v,
            ),
            SwitchListTile(
              title: const Text('Online ব্যর্থ হলে Offline ভয়েস ব্যবহার'),
              subtitle: const Text('ইন্টারনেট না থাকলে ডিভাইসের ভয়েসে পড়বে (যদি থাকে)'),
              value: st.fallbackOffline,
              onChanged: (v) => st.fallbackOffline = v,
            ),
            if (s.hub.system is AndroidSystemEngine) _AndroidEnginePicker(engine: s.hub.system as AndroidSystemEngine),

            _h(context, 'Online TTS keys'),
            _KeyField(
              label: 'Azure Speech key',
              value: st.azureKey,
              obscure: true,
              onSaved: (v) => st.azureKey = v,
              help: 'portal.azure.com → Create "Speech service" → Keys and Endpoint',
            ),
            _KeyField(
              label: 'Azure region (e.g. eastus, southeastasia)',
              value: st.azureRegion,
              onSaved: (v) => st.azureRegion = v,
            ),
            _KeyField(
              label: 'Google Cloud API key (TTS + Vision OCR)',
              value: st.googleKey,
              obscure: true,
              onSaved: (v) => st.googleKey = v,
              help: 'console.cloud.google.com → enable "Cloud Text-to-Speech API" and "Cloud Vision API" → Credentials → API key',
            ),

            _h(context, 'OCR (স্ক্যান করা PDF / ছবি)'),
            ListTile(
              title: const Text('OCR mode'),
              trailing: DropdownButton<OcrMode>(
                value: st.ocrMode,
                items: const [
                  DropdownMenuItem(value: OcrMode.auto, child: Text('Auto (offline → online)')),
                  DropdownMenuItem(value: OcrMode.offline, child: Text('Offline (Tesseract)')),
                  DropdownMenuItem(value: OcrMode.online, child: Text('Online (Google Vision)')),
                  DropdownMenuItem(value: OcrMode.off, child: Text('Off')),
                ],
                onChanged: (v) {
                  if (v != null) st.ocrMode = v;
                },
              ),
            ),
            ListTile(
              title: const Text('Tesseract model'),
              subtitle: const Text('best = বেশি নির্ভুল, fast = ছোট ও দ্রুত'),
              trailing: DropdownButton<String>(
                value: st.tessModel,
                items: const [
                  DropdownMenuItem(value: 'best', child: Text('best')),
                  DropdownMenuItem(value: 'fast', child: Text('fast')),
                ],
                onChanged: (v) {
                  if (v != null) st.tessModel = v;
                },
              ),
            ),
            _OcrDownload(ocr: s.ocr),
            if (Platform.isWindows)
              ListTile(
                title: const Text('tesseract.exe path'),
                subtitle: Text(st.tesseractPath.isEmpty ? 'Auto detect (C:\\Program Files\\Tesseract-OCR)' : st.tesseractPath),
                trailing: TextButton(
                  child: const Text('Browse'),
                  onPressed: () async {
                    final r = await FilePicker.platform.pickFiles(type: FileType.custom, allowedExtensions: ['exe']);
                    final p = r?.files.single.path;
                    if (p != null) st.tesseractPath = p;
                  },
                ),
              ),

            _h(context, 'Audio export'),
            ListTile(
              title: const Text('Default format'),
              trailing: SegmentedButton<AudioFormat>(
                segments: const [
                  ButtonSegment(value: AudioFormat.mp3, label: Text('MP3')),
                  ButtonSegment(value: AudioFormat.wav, label: Text('WAV')),
                ],
                selected: {st.exportFormat},
                onSelectionChanged: (v) => st.exportFormat = v.first,
              ),
            ),
            ListTile(
              title: Text('Sentence pause: ${st.sentencePauseMs} ms (WAV/Windows MP3)'),
              subtitle: Slider(
                min: 0,
                max: 1000,
                divisions: 20,
                value: st.sentencePauseMs.toDouble(),
                onChanged: (v) => st.sentencePauseMs = v.round(),
              ),
            ),

            _h(context, 'Display'),
            SwitchListTile(
              title: const Text('পড়ার সময় স্ক্রিন চালু রাখুন'),
              subtitle: const Text('পড়া চলাকালীন ফোনের স্ক্রিন নিজে থেকে বন্ধ হবে না; থামালে আবার স্বাভাবিক নিয়মে বন্ধ হবে'),
              value: st.keepScreenOn,
              onChanged: (v) => st.keepScreenOn = v,
            ),
            ListTile(
              title: Text('Font size: ${st.fontSize.round()}'),
              subtitle: Slider(min: 12, max: 40, value: st.fontSize, onChanged: (v) => st.fontSize = v),
            ),
            ListTile(
              title: const Text('Theme'),
              trailing: DropdownButton<ThemeMode>(
                value: st.themeMode,
                items: const [
                  DropdownMenuItem(value: ThemeMode.system, child: Text('System')),
                  DropdownMenuItem(value: ThemeMode.light, child: Text('Light')),
                  DropdownMenuItem(value: ThemeMode.dark, child: Text('Dark')),
                ],
                onChanged: (v) {
                  if (v != null) st.themeMode = v;
                },
              ),
            ),
            ListTile(
              leading: const Icon(Icons.cleaning_services),
              title: const Text('Clear audio cache'),
              onTap: () async {
                await s.hub.clearCache();
                if (context.mounted) {
                  ScaffoldMessenger.of(context).showSnackBar(const SnackBar(content: Text('Cache cleared')));
                }
              },
            ),
            const SizedBox(height: 24),
          ],
        ),
      ),
    );
  }

  static Widget _h(BuildContext context, String t) => Padding(
        padding: const EdgeInsets.fromLTRB(4, 20, 4, 8),
        child: Text(t, style: Theme.of(context).textTheme.titleMedium?.copyWith(color: Theme.of(context).colorScheme.primary)),
      );
}

class _KeyField extends StatefulWidget {
  const _KeyField({required this.label, required this.value, required this.onSaved, this.obscure = false, this.help});
  final String label;
  final String value;
  final bool obscure;
  final String? help;
  final ValueChanged<String> onSaved;

  @override
  State<_KeyField> createState() => _KeyFieldState();
}

class _KeyFieldState extends State<_KeyField> {
  late final _ctl = TextEditingController(text: widget.value);
  bool _hidden = true;

  @override
  void dispose() {
    _ctl.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    return Padding(
      padding: const EdgeInsets.symmetric(vertical: 6),
      child: TextField(
        controller: _ctl,
        obscureText: widget.obscure && _hidden,
        decoration: InputDecoration(
          labelText: widget.label,
          helperText: widget.help,
          helperMaxLines: 2,
          border: const OutlineInputBorder(),
          suffixIcon: Row(mainAxisSize: MainAxisSize.min, children: [
            if (widget.obscure)
              IconButton(
                icon: Icon(_hidden ? Icons.visibility : Icons.visibility_off),
                onPressed: () => setState(() => _hidden = !_hidden),
              ),
            IconButton(
              icon: const Icon(Icons.check),
              tooltip: 'Save',
              onPressed: () {
                widget.onSaved(_ctl.text);
                ScaffoldMessenger.of(context).showSnackBar(const SnackBar(content: Text('Saved')));
              },
            ),
          ]),
        ),
        onSubmitted: widget.onSaved,
      ),
    );
  }
}

class _OcrDownload extends StatefulWidget {
  const _OcrDownload({required this.ocr});
  final OcrService ocr;

  @override
  State<_OcrDownload> createState() => _OcrDownloadState();
}

class _OcrDownloadState extends State<_OcrDownload> {
  String? _progress;
  late Future<List<String>> _missing;
  String? _model;

  @override
  Widget build(BuildContext context) {
    final model = widget.ocr.settings.tessModel;
    if (_model != model) {
      _model = model;
      _missing = widget.ocr.tessdata.missing(model);
    }
    return FutureBuilder<List<String>>(
      future: _missing,
      builder: (context, snap) {
        final miss = snap.data;
        final sizes = TessdataManager.sizesMb[model]!;
        final mb = (miss ?? const []).fold<double>(0, (a, l) => a + (sizes[l] ?? 0));
        return ListTile(
          leading: const Icon(Icons.download),
          title: Text(miss == null
              ? 'Checking OCR models…'
              : miss.isEmpty
                  ? 'Offline OCR models ready (ben, ara, eng)'
                  : 'Download OCR models: ${miss.join(', ')} (~${mb.toStringAsFixed(1)} MB)'),
          subtitle: _progress != null ? Text(_progress!) : null,
          trailing: (miss != null && miss.isNotEmpty && _progress == null)
              ? FilledButton(
                  onPressed: () async {
                    setState(() => _progress = 'Starting…');
                    try {
                      await widget.ocr.tessdata.download(model,
                          onProgress: (l, p) => setState(() => _progress = '$l: ${(p * 100).round()}%'));
                      setState(() {
                        _progress = null;
                        _missing = widget.ocr.tessdata.missing(model);
                      });
                    } catch (e) {
                      setState(() => _progress = 'Failed: $e');
                    }
                  },
                  child: const Text('Download'),
                )
              : null,
        );
      },
    );
  }
}

class _AndroidEnginePicker extends StatefulWidget {
  const _AndroidEnginePicker({required this.engine});
  final AndroidSystemEngine engine;

  @override
  State<_AndroidEnginePicker> createState() => _AndroidEnginePickerState();
}

class _AndroidEnginePickerState extends State<_AndroidEnginePicker> {
  late final Future<List<(String, String)>> _engines = widget.engine.engines();

  @override
  Widget build(BuildContext context) {
    final st = AppScope.of(context).settings;
    return FutureBuilder<List<(String, String)>>(
      future: _engines,
      builder: (context, snap) {
        final list = snap.data ?? const [];
        final current = list.any((e) => e.$1 == st.androidEngine) ? st.androidEngine : '';
        return ListTile(
          title: const Text('Android TTS engine'),
          subtitle: const Text('Google Speech Services সবচেয়ে ভালো বাংলা/আরবি সমর্থন দেয়'),
          trailing: DropdownButton<String>(
            value: current,
            items: [
              const DropdownMenuItem(value: '', child: Text('System default')),
              for (final e in list) DropdownMenuItem(value: e.$1, child: Text(e.$2)),
            ],
            onChanged: (v) async {
              final hub = AppScope.of(context).hub;
              st.androidEngine = v ?? '';
              await widget.engine.setEngine(v);
              hub.invalidateVoices(EngineIds.system);
              if (context.mounted) setState(() {});
            },
          ),
        );
      },
    );
  }
}
