import 'dart:io';
import 'dart:typed_data';

import 'wav.dart';

/// Streams mono 16-bit PCM into a WAV file without keeping the whole
/// recording in memory (long books can be hours of audio).
class WavFileWriter {
  WavFileWriter._(this._raf, this.sampleRate);

  static Future<WavFileWriter> create(String path, {int sampleRate = 24000}) async {
    final raf = await File(path).open(mode: FileMode.write);
    await raf.writeFrom(Uint8List(44)); // header placeholder
    return WavFileWriter._(raf, sampleRate);
  }

  final RandomAccessFile _raf;
  final int sampleRate;
  int _samples = 0;

  Duration get duration => Duration(microseconds: _samples * 1000000 ~/ sampleRate);

  Future<void> add(PcmAudio clip) async {
    final r = Wav.resample(clip, sampleRate).samples;
    final bytes = ByteData(r.length * 2);
    for (var i = 0; i < r.length; i++) {
      bytes.setInt16(i * 2, r[i], Endian.little);
    }
    await _raf.writeFrom(bytes.buffer.asUint8List());
    _samples += r.length;
  }

  Future<void> addSilence(Duration d) async {
    if (d <= Duration.zero) return;
    final n = sampleRate * d.inMicroseconds ~/ 1000000;
    await _raf.writeFrom(Uint8List(n * 2));
    _samples += n;
  }

  Future<void> close() async {
    final header = Wav.encode(PcmAudio(Int16List(0), sampleRate));
    final bd = ByteData.sublistView(header);
    final dataLen = _samples * 2;
    bd.setUint32(4, 36 + dataLen, Endian.little);
    bd.setUint32(40, dataLen, Endian.little);
    await _raf.setPosition(0);
    await _raf.writeFrom(header);
    await _raf.close();
  }
}
