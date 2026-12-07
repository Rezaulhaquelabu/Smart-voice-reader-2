import 'package:flutter/material.dart';

import '../app_services.dart';
import '../controllers/reader_controller.dart';
import '../core/text/lang.dart';
import 'voice_picker.dart';

/// Play / Pause / Resume / Stop / previous / next, speed and voice info.
class PlayerBar extends StatelessWidget {
  const PlayerBar({super.key});

  @override
  Widget build(BuildContext context) {
    final s = AppScope.of(context);
    final r = s.reader;
    return ListenableBuilder(
      listenable: Listenable.merge([r, s.settings]),
      builder: (context, _) {
        final doc = r.document;
        final total = doc?.segments.length ?? 0;
        final seg = r.currentSegment;
        final lang = seg == null ? null : r.langFor(seg);
        final scheme = Theme.of(context).colorScheme;
        return Material(
          elevation: 8,
          color: scheme.surfaceContainer,
          child: SafeArea(
            top: false,
            child: Padding(
              padding: const EdgeInsets.fromLTRB(8, 6, 8, 6),
              child: Column(
                mainAxisSize: MainAxisSize.min,
                children: [
                  if (total > 0)
                    LinearProgressIndicator(value: total == 0 ? 0 : (r.currentIndex + 1) / total, minHeight: 3),
                  const SizedBox(height: 4),
                  Row(
                    children: [
                      IconButton(tooltip: 'Previous sentence', icon: const Icon(Icons.skip_previous), onPressed: r.previous),
                      _PlayButton(reader: r),
                      IconButton(
                        tooltip: 'Stop',
                        icon: const Icon(Icons.stop),
                        onPressed: r.state == PlaybackState.idle ? null : r.stop,
                      ),
                      IconButton(tooltip: 'Next sentence', icon: const Icon(Icons.skip_next), onPressed: r.next),
                      const SizedBox(width: 8),
                      Expanded(
                        child: Column(
                          crossAxisAlignment: CrossAxisAlignment.start,
                          mainAxisSize: MainAxisSize.min,
                          children: [
                            Text(
                              lang == null
                                  ? '—'
                                  : '${lang.nativeName} • ${r.currentVoice?.name ?? 'voice: auto'}',
                              maxLines: 1,
                              overflow: TextOverflow.ellipsis,
                              style: Theme.of(context).textTheme.bodyMedium,
                            ),
                            Text('${total == 0 ? 0 : r.currentIndex + 1} / $total',
                                style: Theme.of(context).textTheme.bodySmall),
                          ],
                        ),
                      ),
                      IconButton(
                        tooltip: 'Voices',
                        icon: const Icon(Icons.record_voice_over),
                        onPressed: () => showModalBottomSheet<void>(
                          context: context,
                          isScrollControlled: true,
                          builder: (_) => const VoicePickerSheet(),
                        ),
                      ),
                    ],
                  ),
                  Row(
                    children: [
                      const Icon(Icons.speed, size: 18),
                      Expanded(
                        child: Slider(
                          min: 0.5,
                          max: 2.5,
                          divisions: 20,
                          value: s.settings.speed,
                          label: '${s.settings.speed.toStringAsFixed(1)}×',
                          onChanged: (v) => s.settings.speed = v,
                        ),
                      ),
                      SizedBox(width: 44, child: Text('${s.settings.speed.toStringAsFixed(1)}×')),
                      Tooltip(
                        message: 'ভাষা অনুযায়ী ভয়েস পরিবর্তন',
                        child: FilterChip(
                          label: const Text('Auto'),
                          selected: s.settings.autoLanguage,
                          onSelected: (v) => s.settings.autoLanguage = v,
                        ),
                      ),
                      if (!s.settings.autoLanguage) ...[
                        const SizedBox(width: 6),
                        DropdownButton<Lang>(
                          value: s.settings.fixedLang,
                          underline: const SizedBox(),
                          items: [for (final l in Lang.values) DropdownMenuItem(value: l, child: Text(l.nativeName))],
                          onChanged: (l) {
                            if (l != null) s.settings.fixedLang = l;
                          },
                        ),
                      ],
                    ],
                  ),
                ],
              ),
            ),
          ),
        );
      },
    );
  }
}

class _PlayButton extends StatelessWidget {
  const _PlayButton({required this.reader});
  final ReaderController reader;

  @override
  Widget build(BuildContext context) {
    final st = reader.state;
    final Widget icon = switch (st) {
      PlaybackState.loading => const SizedBox(width: 26, height: 26, child: CircularProgressIndicator(strokeWidth: 3)),
      PlaybackState.playing => const Icon(Icons.pause, size: 32),
      _ => const Icon(Icons.play_arrow, size: 32),
    };
    final tip = switch (st) {
      PlaybackState.playing => 'Pause',
      PlaybackState.paused => 'Resume',
      PlaybackState.loading => 'Cancel',
      PlaybackState.idle => 'Play',
    };
    return IconButton.filled(tooltip: tip, iconSize: 32, onPressed: reader.togglePlay, icon: icon);
  }
}
