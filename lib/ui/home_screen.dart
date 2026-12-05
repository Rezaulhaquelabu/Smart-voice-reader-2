import 'dart:async';
import 'dart:io';

import 'package:file_picker/file_picker.dart';
import 'package:flutter/material.dart';

import '../app_services.dart';
import '../core/document.dart';
import '../core/document_loader.dart';
import '../core/extract/txt_extractor.dart';
import 'export_dialog.dart';
import 'pdf_reader_view.dart';
import 'player_bar.dart';
import 'reader_view.dart';
import 'settings_screen.dart';
import 'voice_check_screen.dart';

class HomeScreen extends StatefulWidget {
  const HomeScreen({super.key});

  @override
  State<HomeScreen> createState() => _HomeScreenState();
}

class _HomeScreenState extends State<HomeScreen> {
  StreamSubscription<String>? _msgSub;
  bool _subscribed = false;

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    if (_subscribed) return;
    _subscribed = true;
    _msgSub = AppScope.of(context).reader.messages.listen((m) {
      if (!mounted) return;
      ScaffoldMessenger.of(context).showSnackBar(SnackBar(content: Text(m), duration: const Duration(seconds: 6)));
    });
  }

  @override
  void dispose() {
    _msgSub?.cancel();
    super.dispose();
  }

  Future<void> _pickFile({bool forceOcr = false}) async {
    final result = await FilePicker.platform.pickFiles(
      type: FileType.custom,
      allowedExtensions: DocumentLoader.extensions,
      dialogTitle: 'ফাইল খুলুন / Open document',
    );
    final path = result?.files.single.path;
    if (path == null) return;
    await _openPath(path, forceOcr: forceOcr);
  }

  Future<void> _openPath(String path, {bool forceOcr = false}) async {
    final s = AppScope.of(context);
    final progress = ValueNotifier<LoadProgress>(LoadProgress('খোলা হচ্ছে…'));
    var cancelled = false;
    final nav = Navigator.of(context);
    showDialog<void>(
      context: context,
      barrierDismissible: false,
      builder: (ctx) => AlertDialog(
        title: const Text('ডকুমেন্ট লোড হচ্ছে'),
        content: ValueListenableBuilder<LoadProgress>(
          valueListenable: progress,
          builder: (_, p, __) => Column(mainAxisSize: MainAxisSize.min, children: [
            LinearProgressIndicator(value: p.fraction),
            const SizedBox(height: 12),
            Text(p.message),
          ]),
        ),
        actions: [
          TextButton(onPressed: () => cancelled = true, child: const Text('Cancel')),
        ],
      ),
    );
    try {
      final doc = await s.loader.load(path,
          forceOcr: forceOcr, onProgress: (p) => progress.value = p, isCancelled: () => cancelled);
      nav.pop();
      if (doc.isEmpty) {
        _toast(doc.scannedPages.isNotEmpty
            ? 'কোনো লেখা পাওয়া যায়নি — এটি স্ক্যান করা PDF। Settings → OCR থেকে OCR চালু/ডাউনলোড করুন।'
            : 'এই ফাইলে পড়ার মতো কোনো লেখা পাওয়া যায়নি।');
        return;
      }
      s.reader.open(doc);
      s.settings.addRecent(path);
      if (doc.ocrPages.isNotEmpty) {
        _toast('OCR ব্যবহার করা হয়েছে: ${doc.ocrPages.length} পৃষ্ঠা');
      } else if (doc.scannedPages.isNotEmpty) {
        _toast('${doc.scannedPages.length}টি স্ক্যান করা পৃষ্ঠা পড়া যায়নি (OCR প্রস্তুত নয়)।');
      }
    } catch (e) {
      nav.pop();
      if (!mounted) return;
      showDialog<void>(
        context: context,
        builder: (ctx) => AlertDialog(
          title: const Text('ফাইল খোলা যায়নি'),
          content: Text('$e'),
          actions: [TextButton(onPressed: () => Navigator.pop(ctx), child: const Text('OK'))],
        ),
      );
    } finally {
      progress.dispose();
    }
  }

  Future<void> _pasteText() async {
    final ctl = TextEditingController();
    final text = await showDialog<String>(
      context: context,
      builder: (ctx) => AlertDialog(
        title: const Text('লেখা পেস্ট করুন'),
        content: SizedBox(
          width: 560,
          child: TextField(
            controller: ctl,
            maxLines: 12,
            minLines: 6,
            decoration: const InputDecoration(border: OutlineInputBorder(), hintText: 'বাংলা / English / العربية'),
          ),
        ),
        actions: [
          TextButton(onPressed: () => Navigator.pop(ctx), child: const Text('Cancel')),
          FilledButton(onPressed: () => Navigator.pop(ctx, ctl.text), child: const Text('পড়ুন')),
        ],
      ),
    );
    ctl.dispose();
    if (text == null || text.trim().isEmpty || !mounted) return;
    AppScope.of(context).reader.open(ReaderDocument(title: 'Pasted text', paragraphs: TxtExtractor.paragraphs(text)));
  }

  void _toast(String m) {
    if (!mounted) return;
    ScaffoldMessenger.of(context).showSnackBar(SnackBar(content: Text(m)));
  }

  @override
  Widget build(BuildContext context) {
    final s = AppScope.of(context);
    return ListenableBuilder(
      listenable: s.reader,
      builder: (context, _) {
        final doc = s.reader.document;
        return Scaffold(
          appBar: AppBar(
            title: Text(doc?.title ?? 'Smart voice reader by Dr. Reza', overflow: TextOverflow.ellipsis),
            actions: [
              if (doc != null && doc.hasPdfLayout)
                IconButton(
                  tooltip: s.reader.pdfView ? 'Text view' : 'PDF view',
                  icon: Icon(s.reader.pdfView ? Icons.article_outlined : Icons.picture_as_pdf_outlined),
                  onPressed: () => s.reader.pdfView = !s.reader.pdfView,
                ),
              IconButton(tooltip: 'Open file', icon: const Icon(Icons.folder_open), onPressed: _pickFile),
              PopupMenuButton<String>(
                onSelected: (v) async {
                  switch (v) {
                    case 'paste':
                      await _pasteText();
                    case 'ocr':
                      await _pickFile(forceOcr: true);
                    case 'export':
                      if (doc != null) await showExportDialog(context, doc);
                    case 'voices':
                      await Navigator.push(context, MaterialPageRoute(builder: (_) => const VoiceCheckScreen()));
                    case 'settings':
                      await Navigator.push(context, MaterialPageRoute(builder: (_) => const SettingsScreen()));
                  }
                },
                itemBuilder: (_) => [
                  const PopupMenuItem(value: 'paste', child: ListTile(leading: Icon(Icons.content_paste), title: Text('Paste text'))),
                  const PopupMenuItem(value: 'ocr', child: ListTile(leading: Icon(Icons.document_scanner), title: Text('Open with OCR (scanned)'))),
                  PopupMenuItem(enabled: doc != null, value: 'export', child: const ListTile(leading: Icon(Icons.save_alt), title: Text('Save audio (MP3/WAV)'))),
                  const PopupMenuItem(value: 'voices', child: ListTile(leading: Icon(Icons.record_voice_over), title: Text('Voice check'))),
                  const PopupMenuItem(value: 'settings', child: ListTile(leading: Icon(Icons.settings), title: Text('Settings'))),
                ],
              ),
            ],
          ),
          body: doc == null
              ? _welcome(s)
              : (doc.hasPdfLayout && s.reader.pdfView)
                  ? PdfReaderView(key: ValueKey('pdf:${doc.sourcePath}'))
                  : const ReaderView(),
          bottomNavigationBar: doc == null ? null : const PlayerBar(),
        );
      },
    );
  }

  Widget _welcome(AppServices s) {
    final recent = s.settings.recentFiles.where((p) => File(p).existsSync()).toList();
    return Center(
      child: ConstrainedBox(
        constraints: const BoxConstraints(maxWidth: 640),
        child: ListView(
          padding: const EdgeInsets.all(24),
          shrinkWrap: true,
          children: [
            Icon(Icons.record_voice_over, size: 72, color: Theme.of(context).colorScheme.primary),
            const SizedBox(height: 12),
            Text('Smart voice reader by Dr. Reza', textAlign: TextAlign.center, style: Theme.of(context).textTheme.headlineMedium),
            const SizedBox(height: 6),
            const Text('বাংলা • English • العربية — PDF, DOCX, DOC, TXT, EPUB, HTML', textAlign: TextAlign.center),
            const SizedBox(height: 24),
            FilledButton.icon(onPressed: _pickFile, icon: const Icon(Icons.folder_open), label: const Text('ফাইল খুলুন')),
            const SizedBox(height: 8),
            OutlinedButton.icon(onPressed: _pasteText, icon: const Icon(Icons.content_paste), label: const Text('লেখা পেস্ট করুন')),
            const SizedBox(height: 8),
            OutlinedButton.icon(
              onPressed: () => Navigator.push(context, MaterialPageRoute(builder: (_) => const VoiceCheckScreen())),
              icon: const Icon(Icons.fact_check),
              label: const Text('ভয়েস যাচাই (Voice check)'),
            ),
            if (recent.isNotEmpty) ...[
              const SizedBox(height: 24),
              Text('সাম্প্রতিক ফাইল', style: Theme.of(context).textTheme.titleMedium),
              for (final p in recent)
                ListTile(
                  leading: const Icon(Icons.description_outlined),
                  title: Text(p.split(Platform.pathSeparator).last),
                  subtitle: Text(p, maxLines: 1, overflow: TextOverflow.ellipsis),
                  onTap: () => _openPath(p),
                ),
            ],
          ],
        ),
      ),
    );
  }
}
