import 'dart:typed_data';

/// 16-bit PCM audio held in memory (mono or downmixed to mono).
class PcmAudio {
  PcmAudio(this.samples, this.sampleRate);
  final Int16List samples;
  final int sampleRate;

  Duration get duration =>
      Duration(microseconds: samples.length * 1000000 ~/ sampleRate);
}

/// Minimal RIFF/WAVE reader & writer with resampling, used to merge
/// per-sentence speech into one exported file.
class Wav {
  /// Parses PCM WAV (8/16/24/32-bit int, or 32-bit float), any channel count,
  /// and returns mono 16-bit samples.
  static PcmAudio parse(Uint8List bytes) {
    final bd = ByteData.sublistView(bytes);
    if (bytes.length < 12 ||
        String.fromCharCodes(bytes.sublist(0, 4)) != 'RIFF' ||
        String.fromCharCodes(bytes.sublist(8, 12)) != 'WAVE') {
      throw const FormatException('Not a WAV file');
    }
    var pos = 12;
    int? format, channels, rate, bits;
    int? dataStart, dataLen;
    while (pos + 8 <= bytes.length) {
      final id = String.fromCharCodes(bytes.sublist(pos, pos + 4));
      var len = bd.getUint32(pos + 4, Endian.little);
      final body = pos + 8;
      if (id == 'fmt ') {
        format = bd.getUint16(body, Endian.little);
        channels = bd.getUint16(body + 2, Endian.little);
        rate = bd.getUint32(body + 4, Endian.little);
        bits = bd.getUint16(body + 14, Endian.little);
        if (format == 0xFFFE && len >= 26) {
          format = bd.getUint16(body + 24, Endian.little); // extensible subformat
        }
      } else if (id == 'data') {
        // Streaming writers sometimes leave 0 or 0xFFFFFFFF as length.
        if (len == 0 || body + len > bytes.length) len = bytes.length - body;
        dataStart = body;
        dataLen = len;
        break;
      }
      pos = body + len + (len & 1);
    }
    if (format == null || dataStart == null || channels == null || rate == null || bits == null) {
      throw const FormatException('WAV header incomplete');
    }
    if (format != 1 && format != 3) {
      throw FormatException('Unsupported WAV encoding $format');
    }
    final bps = bits ~/ 8;
    final frame = bps * channels;
    final frames = dataLen! ~/ frame;
    final out = Int16List(frames);
    for (var f = 0; f < frames; f++) {
      var acc = 0.0;
      for (var c = 0; c < channels; c++) {
        final o = dataStart + f * frame + c * bps;
        double v;
        if (format == 3 && bits == 32) {
          v = bd.getFloat32(o, Endian.little) * 32767.0;
        } else {
          switch (bits) {
            case 8:
              v = (bytes[o] - 128) * 256.0;
            case 16:
              v = bd.getInt16(o, Endian.little).toDouble();
            case 24:
              var s = bytes[o] | (bytes[o + 1] << 8) | (bytes[o + 2] << 16);
              if (s & 0x800000 != 0) s -= 0x1000000;
              v = s / 256.0;
            case 32:
              v = bd.getInt32(o, Endian.little) / 65536.0;
            default:
              throw FormatException('Unsupported bit depth $bits');
          }
        }
        acc += v;
      }
      out[f] = (acc / channels).round().clamp(-32768, 32767);
    }
    return PcmAudio(out, rate);
  }

  /// Wraps raw little-endian 16-bit mono PCM (e.g. Google LINEAR16 without
  /// header) as [PcmAudio].
  static PcmAudio fromRawPcm16(Uint8List raw, int sampleRate) {
    final n = raw.length ~/ 2;
    final out = Int16List(n);
    final bd = ByteData.sublistView(raw);
    for (var i = 0; i < n; i++) {
      out[i] = bd.getInt16(i * 2, Endian.little);
    }
    return PcmAudio(out, sampleRate);
  }

  /// Linear-interpolation resampler (adequate for speech).
  static PcmAudio resample(PcmAudio a, int targetRate) {
    if (a.sampleRate == targetRate || a.samples.isEmpty) {
      return PcmAudio(a.samples, targetRate);
    }
    final ratio = a.sampleRate / targetRate;
    final n = (a.samples.length / ratio).floor();
    final out = Int16List(n);
    final src = a.samples;
    for (var i = 0; i < n; i++) {
      final x = i * ratio;
      final i0 = x.floor();
      final i1 = i0 + 1 < src.length ? i0 + 1 : i0;
      final frac = x - i0;
      out[i] = (src[i0] + (src[i1] - src[i0]) * frac).round();
    }
    return PcmAudio(out, targetRate);
  }

  static Int16List silence(int sampleRate, Duration d) =>
      Int16List(sampleRate * d.inMicroseconds ~/ 1000000);

  /// Concatenates clips (resampled to [sampleRate]) with optional gaps.
  static PcmAudio concat(List<PcmAudio> parts, int sampleRate,
      {List<Duration>? gapsAfter}) {
    final chunks = <Int16List>[];
    var total = 0;
    for (var i = 0; i < parts.length; i++) {
      final r = resample(parts[i], sampleRate).samples;
      chunks.add(r);
      total += r.length;
      final gap = gapsAfter != null && i < gapsAfter.length ? gapsAfter[i] : Duration.zero;
      if (gap > Duration.zero) {
        final s = silence(sampleRate, gap);
        chunks.add(s);
        total += s.length;
      }
    }
    final out = Int16List(total);
    var o = 0;
    for (final c in chunks) {
      out.setAll(o, c);
      o += c.length;
    }
    return PcmAudio(out, sampleRate);
  }

  /// Encodes mono 16-bit PCM as a WAV file.
  static Uint8List encode(PcmAudio a) {
    final dataLen = a.samples.length * 2;
    final b = ByteData(44 + dataLen);
    void str(int o, String s) {
      for (var i = 0; i < s.length; i++) {
        b.setUint8(o + i, s.codeUnitAt(i));
      }
    }

    str(0, 'RIFF');
    b.setUint32(4, 36 + dataLen, Endian.little);
    str(8, 'WAVE');
    str(12, 'fmt ');
    b.setUint32(16, 16, Endian.little);
    b.setUint16(20, 1, Endian.little);
    b.setUint16(22, 1, Endian.little);
    b.setUint32(24, a.sampleRate, Endian.little);
    b.setUint32(28, a.sampleRate * 2, Endian.little);
    b.setUint16(32, 2, Endian.little);
    b.setUint16(34, 16, Endian.little);
    str(36, 'data');
    b.setUint32(40, dataLen, Endian.little);
    for (var i = 0; i < a.samples.length; i++) {
      b.setInt16(44 + i * 2, a.samples[i], Endian.little);
    }
    return b.buffer.asUint8List();
  }
}
