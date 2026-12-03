import 'dart:typed_data';

/// MP3 helpers. MP3 is a sequence of independent frames, so clips that share
/// the same sample rate / channel mode can be joined by concatenating their
/// frames once ID3 tags and Xing/Info headers are removed.
class Mp3 {
  static const _bitratesV1L3 = [0, 32, 40, 48, 56, 64, 80, 96, 112, 128, 160, 192, 224, 256, 320];
  static const _bitratesV2L3 = [0, 8, 16, 24, 32, 40, 48, 56, 64, 80, 96, 112, 128, 144, 160];
  static const _rates = {
    3: [44100, 48000, 32000], // MPEG1
    2: [22050, 24000, 16000], // MPEG2
    0: [11025, 12000, 8000], // MPEG2.5
  };

  /// Returns only the audio frames (no ID3v1/ID3v2, no Xing/Info frame).
  static Uint8List frames(Uint8List b) {
    var start = 0;
    if (b.length > 10 && b[0] == 0x49 && b[1] == 0x44 && b[2] == 0x33) {
      final size = (b[6] & 0x7F) << 21 | (b[7] & 0x7F) << 14 | (b[8] & 0x7F) << 7 | (b[9] & 0x7F);
      start = 10 + size + ((b[5] & 0x10) != 0 ? 10 : 0);
    }
    var end = b.length;
    if (end - start > 128 && b[end - 128] == 0x54 && b[end - 127] == 0x41 && b[end - 126] == 0x47) {
      end -= 128;
    }
    final out = BytesBuilder(copy: false);
    var p = start;
    var first = true;
    while (p + 4 <= end) {
      final info = _frameInfo(b, p);
      if (info == null) {
        p++;
        continue;
      }
      final len = info.$1;
      if (p + len > end) break;
      if (first && _isXing(b, p, len, info.$2, info.$3)) {
        first = false;
        p += len;
        continue;
      }
      first = false;
      out.add(Uint8List.sublistView(b, p, p + len));
      p += len;
    }
    return out.takeBytes();
  }

  /// Total duration of MP3 frames (sum of frames' sample counts).
  static Duration duration(Uint8List b) {
    var p = 0;
    var us = 0;
    while (p + 4 <= b.length) {
      final info = _frameInfo(b, p);
      if (info == null) {
        p++;
        continue;
      }
      us += info.$4 * 1000000 ~/ info.$5;
      p += info.$1;
    }
    return Duration(microseconds: us);
  }

  /// Joins several MP3 clips into one stream.
  static Uint8List concat(List<Uint8List> clips) {
    final out = BytesBuilder(copy: false);
    for (final c in clips) {
      out.add(frames(c));
    }
    return out.takeBytes();
  }

  /// (frameLength, versionBits, mono, samplesPerFrame, sampleRate) or null.
  static (int, int, bool, int, int)? _frameInfo(Uint8List b, int p) {
    if (b[p] != 0xFF || (b[p + 1] & 0xE0) != 0xE0) return null;
    final version = (b[p + 1] >> 3) & 3; // 3=V1, 2=V2, 0=V2.5
    final layer = (b[p + 1] >> 1) & 3; // 1 = Layer III
    if (version == 1 || layer != 1) return null;
    final brIdx = (b[p + 2] >> 4) & 0xF;
    final srIdx = (b[p + 2] >> 2) & 3;
    if (brIdx == 0 || brIdx == 15 || srIdx == 3) return null;
    final padding = (b[p + 2] >> 1) & 1;
    final mono = ((b[p + 3] >> 6) & 3) == 3;
    final rate = _rates[version]![srIdx];
    final kbps = version == 3 ? _bitratesV1L3[brIdx] : _bitratesV2L3[brIdx];
    final spf = version == 3 ? 1152 : 576;
    final len = (spf ~/ 8) * kbps * 1000 ~/ rate + padding;
    if (len < 4) return null;
    return (len, version, mono, spf, rate);
  }

  static bool _isXing(Uint8List b, int p, int len, int version, bool mono) {
    final sideInfo = version == 3 ? (mono ? 17 : 32) : (mono ? 9 : 17);
    final o = p + 4 + sideInfo;
    if (o + 4 > p + len) return false;
    final tag = String.fromCharCodes(b.sublist(o, o + 4));
    return tag == 'Xing' || tag == 'Info' || tag == 'VBRI';
  }
}
