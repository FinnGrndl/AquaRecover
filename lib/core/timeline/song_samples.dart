import 'dart:io';
import 'dart:typed_data';

import 'package:flutter/services.dart';

import '../processing/ffmpeg_video_backend.dart';
import 'beat_detection.dart';

/// Decodes a song to mono samples for [BeatDetector], on the device only.
///
/// Apple platforms and Android decode with their own media frameworks over
/// the `aqua_recover/timeline` channel (`decodeAudioPcm`), Windows and other
/// desktops with ffmpeg. WAV files are read in Dart everywhere, so a song
/// can always be analysed when the platform cannot help.
class SongSampleReader {
  SongSampleReader({MethodChannel? channel})
    : _channel = channel ?? const MethodChannel('aqua_recover/timeline');

  final MethodChannel _channel;

  /// Longest stretch of a song that is analysed.
  static const maxSeconds = 600.0;

  /// Mono samples at [BeatDetector.sampleRate], or `null` when the file
  /// cannot be decoded here.
  Future<Float32List?> read(String path) async {
    if (path.toLowerCase().endsWith('.wav')) {
      try {
        final wav = decodeWav(await File(path).readAsBytes());
        if (wav != null) {
          return resample(wav.samples, wav.rate, BeatDetector.sampleRate);
        }
      } on Object {
        // Fall through to the platform decoder.
      }
    }
    if (Platform.isIOS || Platform.isMacOS || Platform.isAndroid) {
      try {
        final samples = await _channel
            .invokeMethod<Float32List>('decodeAudioPcm', {
              'path': path,
              'sampleRate': BeatDetector.sampleRate,
              'maxSeconds': maxSeconds,
            });
        return samples == null || samples.isEmpty ? null : samples;
      } on Object {
        return null;
      }
    }
    final ffmpeg = FfmpegVideoBackend.locate();
    if (ffmpeg == null) return null;
    try {
      final result = await Process.run(ffmpeg, [
        '-v',
        'error',
        '-t',
        '$maxSeconds',
        '-i',
        path,
        '-vn',
        '-ac',
        '1',
        '-ar',
        '${BeatDetector.sampleRate}',
        '-f',
        'f32le',
        '-',
      ], stdoutEncoding: null);
      if (result.exitCode != 0) return null;
      final bytes = result.stdout as List<int>;
      final data = Uint8List.fromList(bytes);
      final count = data.lengthInBytes ~/ 4;
      if (count == 0) return null;
      return Float32List.view(data.buffer, 0, count);
    } on Object {
      return null;
    }
  }

  /// Reads 8, 16, 24, or 32-bit integer and 32-bit float PCM WAV data,
  /// averaging the channels. Returns `null` for anything else.
  static ({Float32List samples, int rate})? decodeWav(Uint8List bytes) {
    if (bytes.length < 44) return null;
    final data = ByteData.sublistView(bytes);
    String tag(int at) => String.fromCharCodes(bytes.sublist(at, at + 4));
    if (tag(0) != 'RIFF' || tag(8) != 'WAVE') return null;
    int? format, channels, rate, bits;
    var offset = 12;
    while (offset + 8 <= bytes.length) {
      final id = tag(offset);
      final size = data.getUint32(offset + 4, Endian.little);
      final body = offset + 8;
      if (id == 'fmt ' && body + 16 <= bytes.length) {
        format = data.getUint16(body, Endian.little);
        channels = data.getUint16(body + 2, Endian.little);
        rate = data.getUint32(body + 4, Endian.little);
        bits = data.getUint16(body + 14, Endian.little);
        if (format == 0xFFFE && size >= 26 && body + 26 <= bytes.length) {
          format = data.getUint16(body + 24, Endian.little);
        }
      } else if (id == 'data') {
        if (format == null || channels == null || rate == null) return null;
        if (channels <= 0 || rate <= 0 || bits == null) return null;
        final width = bits ~/ 8;
        final end = (body + size).clamp(body, bytes.length);
        final frames = (end - body) ~/ (width * channels);
        final out = Float32List(frames);
        for (var f = 0; f < frames; f++) {
          var sum = 0.0;
          for (var c = 0; c < channels; c++) {
            final at = body + (f * channels + c) * width;
            sum += switch ((format, bits)) {
              (1, 8) => (data.getUint8(at) - 128) / 128,
              (1, 16) => data.getInt16(at, Endian.little) / 32768,
              (1, 24) =>
                ((data.getUint8(at) |
                        data.getUint8(at + 1) << 8 |
                        data.getInt8(at + 2) << 16)) /
                    8388608,
              (1, 32) => data.getInt32(at, Endian.little) / 2147483648,
              (3, 32) => data.getFloat32(at, Endian.little),
              _ => double.nan,
            };
          }
          if (sum.isNaN) return null;
          out[f] = sum / channels;
        }
        return (samples: out, rate: rate);
      }
      offset = body + size + (size.isOdd ? 1 : 0);
    }
    return null;
  }

  /// Linear resampling, with a box average first when going down so
  /// cymbals do not fold into the bass range.
  static Float32List resample(Float32List input, int from, int to) {
    if (from == to || input.isEmpty) return input;
    var source = input;
    if (from > to) {
      final width = (from / to).floor();
      if (width > 1) {
        final averaged = Float32List(input.length);
        var sum = 0.0;
        for (var i = 0; i < input.length; i++) {
          sum += input[i];
          if (i >= width) sum -= input[i - width];
          averaged[i] = sum / (i >= width ? width : i + 1);
        }
        source = averaged;
      }
    }
    final length = (source.length * to / from).floor();
    final out = Float32List(length);
    final step = from / to;
    for (var i = 0; i < length; i++) {
      final x = i * step;
      final j = x.floor();
      final t = x - j;
      final a = source[j];
      final b = j + 1 < source.length ? source[j + 1] : a;
      out[i] = a + (b - a) * t;
    }
    return out;
  }
}
