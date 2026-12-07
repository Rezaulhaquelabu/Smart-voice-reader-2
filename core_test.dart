// Unit tests for the platform-independent core: language detection,
// document extraction and audio merging. Run with: flutter test
import 'dart:io';
import 'dart:typed_data';

import 'package:flutter_test/flutter_test.dart';
import 'package:smart_voice_reader/core/audio/mp3.dart';
import 'package:smart_voice_reader/core/audio/wav.dart';
import 'package:smart_voice_reader/core/audio/wav_writer.dart';
import 'package:smart_voice_reader/core/document.dart';
import 'package:smart_voice_reader/core/extract/doc_extractor.dart';
import 'package:smart_voice_reader/core/extract/docx_extractor.dart';
import 'package:smart_voice_reader/core/extract/epub_extractor.dart';
import 'package:smart_voice_reader/core/extract/html_extractor.dart';
import 'package:smart_voice_reader/core/extract/pdf_paragraphs.dart';
import 'package:smart_voice_reader/core/extract/txt_extractor.dart';
import 'package:smart_voice_reader/core/text/arabic_normalizer.dart';
import 'package:smart_voice_reader/core/text/bangla_numbers.dart';
import 'package:smart_voice_reader/core/text/lang.dart';
import 'package:smart_voice_reader/core/text/language_segmenter.dart';
import 'package:smart_voice_reader/core/text/word_estimator.dart';
import 'package:smart_voice_reader/core/tts/azure_engine.dart';

Uint8List fx(String name) => File('test/fixtures/$name').readAsBytesSync();

void main() {
  group('language segmentation', () {
    final doc = ReaderDocument(
      title: 't',
      paragraphs: TxtExtractor.paragraphs(TxtExtractor.decode(fx('mixed.txt'))),
    );

    test('bn → en → ar switch inside one paragraph', () {
      expect(doc.segments.take(3).map((s) => s.lang).toList(), [Lang.bn, Lang.en, Lang.ar]);
    });

    test('Arabic harakat are kept exactly', () {
      expect(doc.segments[2].text, 'بِسْمِ ٱللَّهِ ٱلرَّحْمَٰنِ ٱلرَّحِيمِ');
    });

    test('segment offsets point into the paragraph', () {
      for (final s in doc.segments) {
        expect(doc.paragraphs[s.paragraph].substring(s.start, s.end), s.text);
      }
    });

    test('decimals and abbreviations do not split sentences', () {
      expect(doc.segments.any((s) => s.text.startsWith('Version 3.14 is out!')), isTrue);
      expect(doc.segments.any((s) => s.text.startsWith('Dr. Rahman')), isTrue);
    });

    test('Arabic question mark stays with Arabic', () {
      expect(doc.segments.any((s) => s.lang == Lang.ar && s.text.endsWith('؟')), isTrue);
    });

    test('long sentences are chunked', () {
      final long = List.filled(120, 'শব্দ').join(' ');
      final segs = LanguageSegmenter(maxChunkLength: 100).segmentParagraph(0, long);
      expect(segs.length, greaterThan(4));
      expect(segs.every((s) => s.text.length <= 100), isTrue);
    });

    test('SpeechText maps back to source offsets', () {
      const src = 'قُلْ  هُوَـ ٱللَّهُ';
      final st = SpeechText.build(src, Lang.ar);
      expect(st.text.contains('ـ'), isFalse);
      expect(st.text.contains('  '), isFalse);
      for (var i = 0; i < st.text.length; i++) {
        expect(src[st.toSource(i)], st.text[i]);
      }
    });

    test('estimated word highlight stays inside the text', () {
      const t = 'This is an English sentence.';
      final r = WordEstimator.estimateWord(t, Lang.en, 0.5)!;
      expect(r.$1 >= 0 && r.$2 <= t.length && r.$1 < r.$2, isTrue);
    });
  });

  group('extractors', () {
    test('UTF-16 text', () {
      expect(TxtExtractor.decode(fx('mixed16.txt')), TxtExtractor.decode(fx('mixed.txt')));
    });

    test('DOCX', () {
      final p = DocxExtractor.extract(fx('mixed.docx'));
      expect(p.any((x) => x.contains('ٱلرَّحِيمِ')), isTrue);
      expect(p.any((x) => x.contains('সারণি ঘর')), isTrue);
    });

    test('DOC (Word 97-2003, Unicode pieces)', () {
      final p = DocExtractor.extract(fx('mixed.doc'));
      expect(p.any((x) => x.contains('আমার সোনার বাংলা')), isTrue);
      expect(p.any((x) => x.contains('قُلْ هُوَ ٱللَّهُ أَحَدٌ')), isTrue);
    });

    test('DOC (compressed cp1252 pieces)', () {
      final p = DocExtractor.extract(fx('compressed.doc'));
      expect(p.first, 'Plain English only document for compressed pieces.');
    });

    test('HTML', () {
      final html = HtmlExtractor.decode(fx('mixed.html'));
      final p = HtmlExtractor.extract(html);
      expect(p.first, 'শিরোনাম');
      expect(p.any((x) => x.contains('var x')), isFalse);
      expect(HtmlExtractor.title(html), 'Test Page');
    });

    test('EPUB spine order', () {
      final e = EpubExtractor.extract(fx('book.epub'));
      expect(e.title, 'বই পরীক্ষা');
      expect(e.paragraphs, ['প্রথম অধ্যায়। Chapter one.', 'الفصل الثاني.']);
    });

    test('PDF paragraphs keep character positions on the page', () {
      const raw = 'Smart  voice reader is a long line that continues\n'
          'on the next line and ends here.\n\n'
          'হাইফেন-\nযুক্ত শব্দ। \uFE91\uFEB4\uFEE2 Allah\r\nNext';
      final ps = PdfParagraphBuilder.build(raw);
      expect(ps.length, 2);
      expect(ps[0].text, 'Smart voice reader is a long line that continues on the next line and ends here.');
      expect(ps[1].text, 'হাইফেনযুক্ত শব্দ। بسم Allah Next');
      for (final p in ps) {
        expect(p.sourceIndex.length, p.text.length);
        for (var k = 0; k < p.text.length; k++) {
          final src = raw[p.sourceIndex[k]];
          final ch = p.text[k];
          // Same char, or a space standing for a line break, or a normalized Arabic form.
          expect(src == ch || ch == ' ' || raw.codeUnitAt(p.sourceIndex[k]) >= 0xFB50, isTrue);
        }
      }
      expect(raw[ps[1].sourceIndex[ps[1].text.indexOf('ب')]], '\uFE91');
    });

    test('Arabic presentation forms are normalized', () {
      // "ﺑﺴﻢ" (presentation forms) → "بسم"
      expect(ArabicNormalizer.normalize('ﺑﺴﻢ'), 'بسم');
    });
  });

  group('audio', () {
    test('WAV concat + resample', () {
      final a = PcmAudio(Int16List(22050), 22050);
      final b = PcmAudio(Int16List(24000), 24000);
      final m = Wav.concat([a, b], 24000, gapsAfter: [const Duration(milliseconds: 250)]);
      expect(m.duration.inMilliseconds, closeTo(2250, 2));
      final back = Wav.parse(Wav.encode(m));
      expect(back.samples.length, m.samples.length);
    });

    test('stereo 44.1 kHz WAV is read as mono', () {
      final w = Wav.parse(fx('tone.wav'));
      expect(w.sampleRate, 44100);
      expect(w.duration.inMilliseconds, closeTo(1000, 5));
    });

    test('streaming WAV writer', () async {
      final dir = await Directory.systemTemp.createTemp('svr');
      final path = '${dir.path}/o.wav';
      final w = await WavFileWriter.create(path);
      await w.add(PcmAudio(Int16List(12000), 24000));
      await w.addSilence(const Duration(milliseconds: 500));
      await w.close();
      final r = Wav.parse(File(path).readAsBytesSync());
      expect(r.duration.inMilliseconds, 1000);
      await dir.delete(recursive: true);
    });

    test('MP3 frame concat', () {
      final a = fx('a.mp3'), b = fx('b.mp3');
      final j = Mp3.concat([a, b]);
      expect(Mp3.duration(j), Mp3.duration(Mp3.frames(a)) + Mp3.duration(Mp3.frames(b)));
    });
  });

  test('Bangla numbers are spoken as words', () {
    expect(BanglaNumbers.expand('২০২৬ সালে'), 'দুই হাজার ছাব্বিশ সালে');
    expect(BanglaNumbers.expand('৩.৫ ঘণ্টা'), 'তিন দশমিক পাঁচ ঘণ্টা');
    expect(BanglaNumbers.expand('১,২৫,০০০ টাকা'), 'এক লাখ পঁচিশ হাজার টাকা');
    expect(BanglaNumbers.expand('৭ জন'), 'সাত জন');
    expect(BanglaNumbers.expand('01711'), 'শূন্য এক সাত এক এক');
    expect(BanglaNumbers.words(105), 'একশো পাঁচ');
    expect(BanglaNumbers.words(30000000), 'তিন কোটি');
  });

  test('Azure SSML escapes text and sets rate', () {
    final s = AzureTtsEngine.buildSsml('a < b & "c"', 'bn-BD-NabanitaNeural', 'bn-BD', 1.25);
    expect(s, contains('a &lt; b &amp; &quot;c&quot;'));
    expect(s, contains("rate='+25%'"));
    expect(s, contains("name='bn-BD-NabanitaNeural'"));
  });
}
