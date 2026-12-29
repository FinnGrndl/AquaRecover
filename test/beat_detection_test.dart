import 'dart:math' as math;
import 'dart:typed_data';

import 'package:aqua_recover/core/timeline/beat_detection.dart';
import 'package:aqua_recover/core/timeline/song_samples.dart';
import 'package:flutter_test/flutter_test.dart';

/// A drum loop: kicks on 1 and 3, snares on 2 and 4, closed hats on eighths,
/// starting [offset] seconds in, over a quiet pad so it is not silent.
Float32List drumLoop({
  required double bpm,
  double seconds = 30,
  double offset = 0,
  int rate = BeatDetector.sampleRate,
  int seed = 1,
  double quietIntroSeconds = 0,
}) {
  final random = math.Random(seed);
  final out = Float32List((seconds * rate).round());
  final period = 60 / bpm;
  void hit(double at, double length, double Function(double t) shape) {
    final from = (at * rate).round();
    final to = math.min(out.length, from + (length * rate).round());
    for (var i = math.max(0, from); i < to; i++) {
      out[i] += shape((i - from) / rate);
    }
  }

  for (var i = 0; i < out.length; i++) {
    out[i] = 0.02 * math.sin(2 * math.pi * 220 * i / rate);
  }
  var beat = 0;
  for (var t = offset; t < seconds; t += period, beat++) {
    final quiet = t < quietIntroSeconds ? 0.1 : 1.0;
    if (beat.isEven) {
      hit(
        t,
        0.25,
        (x) => quiet * 0.9 * math.exp(-x * 18) * math.sin(2 * math.pi * 60 * x),
      );
    } else {
      hit(
        t,
        0.15,
        (x) => quiet * 0.5 * math.exp(-x * 25) * (random.nextDouble() * 2 - 1),
      );
    }
    for (final eighth in [0.0, 0.5]) {
      hit(
        t + eighth * period,
        0.04,
        (x) => quiet * 0.15 * math.exp(-x * 80) * (random.nextDouble() * 2 - 1),
      );
    }
  }
  return out;
}

void main() {
  group('BeatDetector', () {
    for (final bpm in [90.0, 120.0, 128.0, 150.0]) {
      test('finds $bpm BPM and lands on the kicks', () {
        const offset = 0.37;
        final grid = const BeatDetector().analyse(
          drumLoop(bpm: bpm, offset: offset),
        );
        expect(grid.estimated, isFalse);
        expect(grid.bpm, closeTo(bpm, bpm * 0.03));
        final period = 60 / bpm;
        // Every beat after the first two seconds sits on the click grid.
        final late = grid.beats.where((b) => b > 2 && b < 28);
        expect(late.length, greaterThan(10));
        for (final beat in late) {
          final phase = ((beat - offset) / period);
          final error = (phase - phase.round()).abs() * period;
          expect(error, lessThan(0.05), reason: 'beat at $beat');
        }
      });
    }

    test('falls back to a steady grid for silence', () {
      final grid = const BeatDetector().analyse(Float32List(11025 * 10));
      expect(grid.estimated, isTrue);
      expect(grid.bpm, 120);
      expect(grid.beats.first, 0);
      expect(grid.beats[1], closeTo(0.5, 1e-9));
    });

    test('skips a quiet intro when looking for the first strong bar', () {
      final grid = const BeatDetector().analyse(
        drumLoop(bpm: 120, quietIntroSeconds: 8),
      );
      final first = grid.beats[grid.firstStrongDownbeat];
      expect(first, greaterThan(7));
      expect(first, lessThan(10.5));
    });
  });

  group('SongSampleReader', () {
    test('reads 16-bit stereo WAV as mono', () {
      final frames = 100;
      final data = ByteData(44 + frames * 4);
      void tag(int at, String s) {
        for (var i = 0; i < 4; i++) {
          data.setUint8(at + i, s.codeUnitAt(i));
        }
      }

      tag(0, 'RIFF');
      data.setUint32(4, 36 + frames * 4, Endian.little);
      tag(8, 'WAVE');
      tag(12, 'fmt ');
      data.setUint32(16, 16, Endian.little);
      data.setUint16(20, 1, Endian.little);
      data.setUint16(22, 2, Endian.little);
      data.setUint32(24, 44100, Endian.little);
      data.setUint32(28, 44100 * 4, Endian.little);
      data.setUint16(32, 4, Endian.little);
      data.setUint16(34, 16, Endian.little);
      tag(36, 'data');
      data.setUint32(40, frames * 4, Endian.little);
      for (var f = 0; f < frames; f++) {
        data.setInt16(44 + f * 4, 16384, Endian.little);
        data.setInt16(46 + f * 4, 0, Endian.little);
      }
      final wav = SongSampleReader.decodeWav(data.buffer.asUint8List());
      expect(wav, isNotNull);
      expect(wav!.rate, 44100);
      expect(wav.samples.length, frames);
      expect(wav.samples.first, closeTo(0.25, 1e-6));
    });

    test('rejects other files', () {
      expect(SongSampleReader.decodeWav(Uint8List(100)), isNull);
    });

    test('resamples to the requested rate', () {
      final input = Float32List(44100)..fillRange(0, 44100, 0.5);
      final out = SongSampleReader.resample(input, 44100, 11025);
      expect(out.length, 11025);
      expect(out[5000], closeTo(0.5, 1e-6));
    });
  });
}
