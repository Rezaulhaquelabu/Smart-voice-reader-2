import 'dart:io';

import 'package:file_picker/file_picker.dart';
import 'package:flutter/material.dart';

import '../app_services.dart';
import '../controllers/export_service.dart';
import '../core/document.dart';
import '../core/tts/tts_models.dart';

/// Lets the user pick MP3/WAV and a range, renders the audio with progress,
/// then asks where to save it.
Future<void> showExportDialog(BuildContext context, ReaderDocument doc) async {
  await showDialog<void>(context: context, barrierDismissible: false, builder: (_) => _ExportDialog(doc: doc));
}

class _ExportDialog extends StatefulWidget {
  const _ExportDialog({required this.doc});
  final ReaderDocument doc;

  @override
  State<_ExportDialog> createState() => _ExportDialogState();
}

class _ExportDialogState extends State<_ExportDialog> {
  late AudioFormat _format;
  bool _fromCurrent = false;
  bool _running = false;
  bool _cancel = false;
  int _done = 0;
  int _total = 0;
  String? _warning;
  String? _error;
  bool _init = false;

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    if (_init) return;
    _init = true;
    _format = AppScope.of(context).settings.exportFormat;
    _checkFormat();
  }

  Future<void> _checkFormat() async {
    final w = await AppScope.of(context).exporter.check(widget.doc, _format);
    if (mounted) setState(() => _warning = w);
  }

  Future<void> _run() async {
    final s = AppScope.of(context);
    s.settings.exportFormat = _format;
    setState(() {
      _running = true;
      _error = null;
      _cancel = false;
    });
    try {
      final from = _fromCurrent ? s.reader.currentIndex : 0;
      final r = await s.exporter.export(
        widget.doc,
        format: _format,
        from: from,
        onProgress: (d, t) {
          if (!mounted) return;
          setState(() {
            _done = d;
            _total = t;
          });
        },
        isCancelled: () => _cancel,
      );
      final name = '${_safe(widget.doc.title)}.${r.format.ext}';
      String? saved;
      if (Platform.isAndroid) {
        final bytes = await File(r.path).readAsBytes();
        saved = await FilePicker.platform.saveFile(dialogTitle: 'Save audio', fileName: name, bytes: bytes);
      } else {
        final target = await FilePicker.platform.saveFile(
          dialogTitle: 'Save audio',
          fileName: name,
          type: FileType.custom,
          allowedExtensions: [r.format.ext],
        );
        if (target != null) {
          final t = target.toLowerCase().endsWith('.${r.format.ext}') ? target : '$target.${r.format.ext}';
          await File(r.path).copy(t);
          saved = t;
        }
      }
      await File(r.path).delete().catchError((_) => File(r.path));
      if (!mounted) return;
      Navigator.pop(context);
      final mins = r.duration.inMinutes, secs = r.duration.inSeconds % 60;
      ScaffoldMessenger.of(context).showSnackBar(SnackBar(
        content: Text(saved == null
            ? 'Not saved'
            : 'Saved ($mins:${secs.toString().padLeft(2, '0')})${r.skipped > 0 ? ' — ${r.skipped} sentences skipped (no voice)' : ''}: $saved'),
        duration: const Duration(seconds: 8),
      ));
    } on ExportException catch (e) {
      setState(() {
        _running = false;
        _error = e.message;
      });
    } catch (e) {
      setState(() {
        _running = false;
        _error = '$e';
      });
    }
  }

  static String _safe(String t) {
    final s = t.replaceAll(RegExp(r'[\\/:*?"<>|#&]'), ' ').replaceAll(RegExp(r'\s+'), ' ').trim();
    return s.isEmpty ? 'audio' : (s.length > 80 ? s.substring(0, 80) : s);
  }

  @override
  Widget build(BuildContext context) {
    return AlertDialog(
      title: const Text('অডিও সংরক্ষণ (Save audio)'),
      content: SizedBox(
        width: 460,
        child: Column(
          mainAxisSize: MainAxisSize.min,
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            SegmentedButton<AudioFormat>(
              segments: const [
                ButtonSegment(value: AudioFormat.mp3, label: Text('MP3')),
                ButtonSegment(value: AudioFormat.wav, label: Text('WAV')),
              ],
              selected: {_format},
              onSelectionChanged: _running
                  ? null
                  : (v) {
                      setState(() => _format = v.first);
                      _checkFormat();
                    },
            ),
            CheckboxListTile(
              contentPadding: EdgeInsets.zero,
              value: _fromCurrent,
              onChanged: _running ? null : (v) => setState(() => _fromCurrent = v ?? false),
              title: const Text('বর্তমান বাক্য থেকে শেষ পর্যন্ত'),
            ),
            if (_warning != null) Text(_warning!, style: TextStyle(color: Theme.of(context).colorScheme.error)),
            if (_running) ...[
              const SizedBox(height: 12),
              LinearProgressIndicator(value: _total == 0 ? null : _done / _total),
              const SizedBox(height: 6),
              Text('$_done / $_total'),
            ],
            if (_error != null) ...[
              const SizedBox(height: 8),
              Text(_error!, style: TextStyle(color: Theme.of(context).colorScheme.error)),
            ],
          ],
        ),
      ),
      actions: [
        TextButton(
          onPressed: () {
            if (_running) {
              _cancel = true;
            } else {
              Navigator.pop(context);
            }
          },
          child: Text(_running ? 'Cancel' : 'Close'),
        ),
        FilledButton(onPressed: _running || _warning != null ? null : _run, child: const Text('Export')),
      ],
    );
  }
}
