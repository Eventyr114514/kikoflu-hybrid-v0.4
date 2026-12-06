import 'dart:io';
import 'dart:typed_data';

/// 纯 Dart 音频时长探测。
///
/// 只读取文件头，不依赖 ffprobe / ffmpeg，也不需要解码。
/// 支持 .flac（STREAMINFO，精确）、.mp3（Xing/Info 帧数或 CBR 码率估算）、
/// .wav（fmt + data 块）。其余格式返回 null。
class AudioDurationProbe {
  AudioDurationProbe._();

  static Future<double?> probe(String path) async {
    final lower = path.toLowerCase();
    try {
      if (lower.endsWith('.flac')) return await probeFlac(path);
      if (lower.endsWith('.mp3')) return await probeMp3(path);
      if (lower.endsWith('.wav')) return await probeWav(path);
    } catch (_) {
      return null;
    }
    return null;
  }

  static Future<Uint8List> _read(RandomAccessFile raf, int pos, int len) async {
    await raf.setPosition(pos);
    final bytes = await raf.read(len);
    return Uint8List.fromList(bytes);
  }

  /// FLAC: 第一个 metadata block 固定是 STREAMINFO(34 字节)。
  static Future<double?> probeFlac(String path) async {
    final raf = await File(path).open();
    try {
      final head = await _read(raf, 0, 42);
      if (head.length < 42) return null;
      if (head[0] != 0x66 || head[1] != 0x4C ||
          head[2] != 0x61 || head[3] != 0x43) {
        return null;
      }
      final blockType = head[4] & 0x7F;
      final blockLen = (head[5] << 16) | (head[6] << 8) | head[7];
      if (blockType != 0 || blockLen < 34) return null;

      // STREAMINFO payload 起点 = 8；打包区在 payload+10，共 8 字节。
      final packed = head.sublist(18, 26);
      var v = 0;
      for (final b in packed) {
        v = (v << 8) | b;
      }
      final sampleRate = (v >> 44) & 0xFFFFF;
      final totalSamples = v & 0xFFFFFFFFF; // 36 bits
      if (sampleRate == 0 || totalSamples == 0) return null;
      return totalSamples / sampleRate;
    } finally {
      await raf.close();
    }
  }

  /// MP3: 优先 Xing/Info 帧数；否则按 CBR 码率估算。
  static Future<double?> probeMp3(String path) async {
    final file = File(path);
    final raf = await file.open();
    try {
      final totalLen = await raf.length();

      var audioStart = 0;
      final first = await _read(raf, 0, 10);
      if (first.length >= 10 &&
          first[0] == 0x49 && first[1] == 0x44 && first[2] == 0x33) {
        final id3Size = ((first[6] & 0x7F) << 21) |
            ((first[7] & 0x7F) << 14) |
            ((first[8] & 0x7F) << 7) |
            (first[9] & 0x7F);
        audioStart = 10 + id3Size;
      }

      final window = await _read(raf, audioStart, 8192);
      var frameAt = -1;
      var version = 0;
      var layer = 0;
      var bitrateIndex = 0;
      var sampleRateIndex = 0;
      var channelMode = 0;

      for (var i = 0; i + 3 < window.length; i++) {
        if (window[i] != 0xFF || (window[i + 1] & 0xE0) != 0xE0) continue;
        final b1 = window[i + 1];
        final b2 = window[i + 2];
        final b3 = window[i + 3];
        version = (b1 >> 3) & 0x03; // 3=MPEG1, 2=MPEG2, 0=MPEG2.5
        layer = (b1 >> 1) & 0x03; // 1=Layer III
        bitrateIndex = (b2 >> 4) & 0x0F;
        sampleRateIndex = (b2 >> 2) & 0x03;
        channelMode = (b3 >> 6) & 0x03; // 3=mono
        if (version == 1) continue;
        if (layer != 1) continue;
        if (bitrateIndex == 0 || bitrateIndex == 15) continue;
        if (sampleRateIndex == 3) continue;
        frameAt = i;
        break;
      }
      if (frameAt < 0) return null;

      const brMpeg1 = [
        0, 32, 40, 48, 56, 64, 80, 96, 112, 128, 160, 192, 224, 256, 320, 0
      ];
      const brMpeg2 = [
        0, 8, 16, 24, 32, 40, 48, 56, 64, 80, 96, 112, 128, 144, 160, 0
      ];
      const srMpeg1 = [44100, 48000, 32000, 0];
      const srMpeg2 = [22050, 24000, 16000, 0];
      const srMpeg25 = [11025, 12000, 8000, 0];

      final bitrateKbps =
          (version == 3 ? brMpeg1 : brMpeg2)[bitrateIndex];
      final sampleRate = (version == 3
              ? srMpeg1
              : (version == 2 ? srMpeg2 : srMpeg25))[sampleRateIndex];
      if (bitrateKbps == 0 || sampleRate == 0) return null;

      final samplesPerFrame = version == 3 ? 1152 : 576;
      final isMono = channelMode == 3;
      final sideInfoLen = version == 3
          ? (isMono ? 17 : 32)
          : (isMono ? 9 : 17);

      final xingAt = frameAt + 4 + sideInfoLen;
      if (xingAt + 8 <= window.length) {
        final tag = String.fromCharCodes(
          window.sublist(xingAt, xingAt + 4),
        );
        if (tag == 'Xing' || tag == 'Info') {
          final flags = (window[xingAt + 4] << 24) |
              (window[xingAt + 5] << 16) |
              (window[xingAt + 6] << 8) |
              window[xingAt + 7];
          if ((flags & 0x01) != 0 && xingAt + 12 <= window.length) {
            final frames = (window[xingAt + 8] << 24) |
                (window[xingAt + 9] << 16) |
                (window[xingAt + 10] << 8) |
                window[xingAt + 11];
            if (frames > 0) {
              return frames * samplesPerFrame / sampleRate;
            }
          }
        }
      }

      final payload = totalLen - (audioStart + frameAt);
      if (payload <= 0) return null;
      return payload * 8 / (bitrateKbps * 1000);
    } finally {
      await raf.close();
    }
  }

  /// WAV: RIFF 块遍历，data 大小 / byteRate。
  static Future<double?> probeWav(String path) async {
    final raf = await File(path).open();
    try {
      final totalLen = await raf.length();
      final head = await _read(raf, 0, 12);
      if (head.length < 12) return null;
      if (head[0] != 0x52 || head[1] != 0x49 ||
          head[2] != 0x46 || head[3] != 0x46) {
        return null;
      }

      var offset = 12;
      int? byteRate;
      int? dataSize;
      while (offset + 8 <= totalLen) {
        final chunk = await _read(raf, offset, 8);
        if (chunk.length < 8) break;
        final id = String.fromCharCodes(chunk.sublist(0, 4));
        final size = (chunk[4] << 24) |
            (chunk[5] << 16) |
            (chunk[6] << 8) |
            chunk[7];
        if (id == 'fmt ') {
          final fmt = await _read(raf, offset + 8, 16);
          if (fmt.length >= 12) {
            byteRate = (fmt[8] << 24) |
                (fmt[9] << 16) |
                (fmt[10] << 8) |
                fmt[11];
          }
        } else if (id == 'data') {
          dataSize = size;
          break;
        }
        offset += 8 + size + (size.isOdd ? 1 : 0);
      }
      if (byteRate == null || byteRate == 0 || dataSize == null) return null;
      return dataSize / byteRate;
    } finally {
      await raf.close();
    }
  }
}
