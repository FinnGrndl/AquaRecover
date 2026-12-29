import 'dart:math' as math;
import 'dart:typed_data';

/// Where the beats of a song fall, found on the device from its samples.
///
/// [beats] are seconds from the start of the file, [downbeats] the subset
/// that starts a bar. [energy] holds the loudness of each beat interval
/// (0…1, relative to the loudest), which the auto edit uses to place the
/// intro before the song gets going.
class BeatGrid {
  const BeatGrid({
    required this.bpm,
    required this.beats,
    required this.duration,
    this.beatsPerBar = 4,
    this.barPhase = 0,
    this.energy = const [],
    this.estimated = false,
  });

  /// A steady grid for when the song could not be read: [bpm] from 0 to
  /// [duration], marked [estimated] so the UI can say the cuts are not
  /// matched to the music.
  factory BeatGrid.steady({required double bpm, required double duration}) {
    final period = 60 / bpm;
    return BeatGrid(
      bpm: bpm,
      duration: duration,
      beats: [for (var t = 0.0; t < duration - 1e-6; t += period) t],
      estimated: true,
    );
  }

  /// Tempo in beats per minute.
  final double bpm;

  /// Beat times in seconds, ascending.
  final List<double> beats;

  /// Length of the analysed audio in seconds.
  final double duration;

  final int beatsPerBar;

  /// Index of the first beat in [beats] that starts a bar (0…beatsPerBar-1).
  final int barPhase;

  /// Relative loudness of each beat interval, `beats.length` long or empty.
  final List<double> energy;

  /// Whether the grid is a guess rather than found in the audio.
  final bool estimated;

  double get period => 60 / bpm;

  /// Beat indices that start a bar.
  Iterable<int> get downbeatIndices sync* {
    for (var i = barPhase; i < beats.length; i += beatsPerBar) {
      yield i;
    }
  }

  List<double> get downbeats => [for (final i in downbeatIndices) beats[i]];

  /// Index of the first beat after which the music is clearly playing:
  /// the first downbeat whose bar reaches half the song's typical loudness.
  /// Quiet fade-ins and spoken intros are skipped this way.
  int get firstStrongDownbeat {
    if (energy.length != beats.length || energy.isEmpty) return barPhase;
    final sorted = [...energy]..sort();
    final typical = sorted[(sorted.length * 0.6).floor()];
    for (final i in downbeatIndices) {
      final end = math.min(energy.length, i + beatsPerBar);
      var sum = 0.0;
      for (var j = i; j < end; j++) {
        sum += energy[j];
      }
      if (end > i && sum / (end - i) >= typical * 0.5) return i;
    }
    return barPhase;
  }
}

/// Finds tempo and beats in mono samples, all on the device.
///
/// The method follows Ellis (2007), "Beat tracking by dynamic programming":
/// a spectral-flux onset envelope, a tempo from its autocorrelation weighted
/// towards 120 BPM, then the beat sequence that best balances strong onsets
/// against an even spacing.
class BeatDetector {
  const BeatDetector({this.minBpm = 60, this.maxBpm = 200});

  final double minBpm, maxBpm;

  /// Samples per second the detector works at; callers should decode to
  /// this rate (any rate works, but this one keeps the FFT small).
  static const sampleRate = 11025;

  static const _window = 1024;
  static const _hop = 256;

  /// Analyses [samples] at [rate] Hz. Returns a steady 120 BPM grid when
  /// the audio is too short or silent to find a beat in.
  BeatGrid analyse(Float32List samples, {int rate = sampleRate}) {
    final duration = samples.length / rate;
    final envelope = onsetEnvelope(samples, rate: rate);
    final frameRate = rate / _hop;
    if (envelope.length < frameRate * 4 || _max(envelope) <= 1e-9) {
      return BeatGrid.steady(bpm: 120, duration: duration);
    }
    final periodFrames = tempoPeriod(envelope, frameRate);
    final beatFrames = trackBeats(envelope, periodFrames);
    final beats = [for (final f in beatFrames) (f * _hop + _window / 2) / rate];
    if (beats.length < 4) {
      return BeatGrid.steady(bpm: 120, duration: duration);
    }
    final energy = _beatEnergy(samples, rate, beats);
    return BeatGrid(
      bpm: 60 * frameRate / periodFrames,
      beats: beats,
      duration: duration,
      barPhase: _barPhase(envelope, beatFrames, energy),
      energy: energy,
    );
  }

  /// Log-magnitude spectral flux per hop, smoothed and normalised to unit
  /// standard deviation; one value every 256 samples.
  static Float64List onsetEnvelope(Float32List samples, {required int rate}) {
    final frames = samples.length < _window
        ? 0
        : (samples.length - _window) ~/ _hop + 1;
    final out = Float64List(frames);
    if (frames == 0) return out;
    final hann = Float64List(_window);
    for (var i = 0; i < _window; i++) {
      hann[i] = 0.5 - 0.5 * math.cos(2 * math.pi * i / _window);
    }
    final bins = _window ~/ 2;
    // Ignore what is above ~5.5 kHz anyway and the DC/rumble below ~40 Hz.
    final lowBin = (40 * _window / rate).ceil().clamp(1, bins - 1);
    final re = Float64List(_window), im = Float64List(_window);
    var previous = Float64List(bins);
    var current = Float64List(bins);
    for (var f = 0; f < frames; f++) {
      final offset = f * _hop;
      for (var i = 0; i < _window; i++) {
        re[i] = samples[offset + i] * hann[i];
        im[i] = 0;
      }
      _fft(re, im);
      var flux = 0.0;
      for (var k = lowBin; k < bins; k++) {
        final magnitude = math.sqrt(re[k] * re[k] + im[k] * im[k]);
        current[k] = math.log(1 + 100 * magnitude);
        if (f > 0) {
          final rise = current[k] - previous[k];
          if (rise > 0) flux += rise;
        }
      }
      out[f] = flux;
      final swap = previous;
      previous = current;
      current = swap;
    }
    // Remove the slow trend so loud passages do not dominate, then scale.
    final trend = _movingAverage(out, (rate / _hop).round());
    for (var i = 0; i < frames; i++) {
      out[i] = math.max(0, out[i] - trend[i]);
    }
    final smoothed = _movingAverage(out, 3);
    var mean = 0.0;
    for (final v in smoothed) {
      mean += v;
    }
    mean /= frames;
    var variance = 0.0;
    for (final v in smoothed) {
      variance += (v - mean) * (v - mean);
    }
    final sd = math.sqrt(variance / frames);
    if (sd > 1e-12) {
      for (var i = 0; i < frames; i++) {
        smoothed[i] /= sd;
      }
    }
    return smoothed;
  }

  /// Beat period in envelope frames: the autocorrelation peak between
  /// [minBpm] and [maxBpm], weighted by a log-normal prior around 120 BPM
  /// and refined with its half and double so a strong off-beat does not
  /// win.
  double tempoPeriod(Float64List envelope, double frameRate) {
    final minLag = (60 * frameRate / maxBpm).floor();
    final maxLag = math.min(
      envelope.length - 1,
      (60 * frameRate / minBpm).ceil(),
    );
    final n = envelope.length;
    final ac = Float64List(maxLag * 2 + 2);
    for (var lag = 1; lag < ac.length && lag < n; lag++) {
      var sum = 0.0;
      for (var i = lag; i < n; i++) {
        sum += envelope[i] * envelope[i - lag];
      }
      ac[lag] = sum / (n - lag);
    }
    final preferred = 60 * frameRate / 120;
    double weighted(int lag) {
      final octaves = math.log(lag / preferred) / math.ln2;
      return ac[lag] * math.exp(-0.5 * octaves * octaves / (0.9 * 0.9));
    }

    var best = minLag;
    var bestScore = double.negativeInfinity;
    for (var lag = minLag; lag <= maxLag; lag++) {
      // A true beat period also lines up at twice its length.
      final twice = 2 * lag < ac.length ? ac[2 * lag] : 0.0;
      final score = weighted(lag) + 0.5 * twice;
      if (score > bestScore) {
        bestScore = score;
        best = lag;
      }
    }
    // Parabolic interpolation for a sub-frame period.
    if (best > 1 && best + 1 < ac.length) {
      final a = ac[best - 1], b = ac[best], c = ac[best + 1];
      final denominator = a - 2 * b + c;
      if (denominator.abs() > 1e-12) {
        final shift = 0.5 * (a - c) / denominator;
        if (shift.abs() < 1) return best + shift;
      }
    }
    return best.toDouble();
  }

  /// Frame indices of the beats: Ellis' dynamic programme with a tightness
  /// of 100 on the log ratio between a gap and [period].
  static List<int> trackBeats(
    Float64List envelope,
    double period, {
    double tightness = 100,
  }) {
    final n = envelope.length;
    final score = Float64List(n);
    final back = Int32List(n)..fillRange(0, n, -1);
    final minGap = (period / 2).round();
    final maxGap = (period * 2).round();
    for (var t = 0; t < n; t++) {
      var bestPrev = -1;
      var bestValue = 0.0;
      for (var gap = minGap; gap <= maxGap; gap++) {
        final prev = t - gap;
        if (prev < 0) break;
        final logRatio = math.log(gap / period);
        final value = score[prev] - tightness * logRatio * logRatio;
        if (bestPrev < 0 || value > bestValue) {
          bestValue = value;
          bestPrev = prev;
        }
      }
      if (bestPrev >= 0) {
        score[t] = envelope[t] + bestValue;
        back[t] = bestPrev;
      } else {
        score[t] = envelope[t];
      }
    }
    // End on the best-scoring frame within the last beat period.
    var last = n - 1;
    final from = math.max(0, n - period.ceil());
    for (var t = from; t < n; t++) {
      if (score[t] > score[last]) last = t;
    }
    final beats = <int>[];
    for (var t = last; t >= 0; t = back[t]) {
      beats.add(t);
    }
    final ordered = beats.reversed.toList();
    // Extend backwards to the start of the song at the found tempo.
    final first = ordered.isEmpty ? 0 : ordered.first;
    final prefix = <int>[];
    for (var t = first - period; t >= 0; t -= period) {
      prefix.add(t.round());
    }
    return [...prefix.reversed, ...ordered];
  }

  /// RMS of each beat interval, scaled so the loudest is 1.
  static List<double> _beatEnergy(
    Float32List samples,
    int rate,
    List<double> beats,
  ) {
    final energy = <double>[];
    for (var i = 0; i < beats.length; i++) {
      final from = (beats[i] * rate).round().clamp(0, samples.length);
      final to =
          (i + 1 < beats.length
                  ? beats[i + 1] * rate
                  : samples.length.toDouble())
              .round()
              .clamp(from, samples.length);
      var sum = 0.0;
      for (var j = from; j < to; j++) {
        sum += samples[j] * samples[j];
      }
      energy.add(to > from ? math.sqrt(sum / (to - from)) : 0);
    }
    final loudest = energy.fold<double>(0, math.max);
    if (loudest <= 0) return energy;
    return [for (final e in energy) e / loudest];
  }

  /// Which of four beats starts a bar: the phase whose beats carry the
  /// strongest onsets and the biggest rises in loudness.
  static int _barPhase(
    Float64List envelope,
    List<int> beatFrames,
    List<double> energy,
  ) {
    var best = 0;
    var bestScore = double.negativeInfinity;
    for (var phase = 0; phase < 4; phase++) {
      var sum = 0.0;
      var count = 0;
      for (var i = phase; i < beatFrames.length; i += 4) {
        final f = beatFrames[i];
        if (f >= 0 && f < envelope.length) sum += envelope[f];
        if (i > 0 && i < energy.length) {
          sum += 2 * math.max(0, energy[i] - energy[i - 1]);
        }
        count++;
      }
      final score = count == 0 ? 0.0 : sum / count;
      if (score > bestScore) {
        bestScore = score;
        best = phase;
      }
    }
    return best;
  }

  static Float64List _movingAverage(Float64List values, int width) {
    final n = values.length;
    final out = Float64List(n);
    if (n == 0) return out;
    final half = math.max(1, width) ~/ 2;
    final prefix = Float64List(n + 1);
    for (var i = 0; i < n; i++) {
      prefix[i + 1] = prefix[i] + values[i];
    }
    for (var i = 0; i < n; i++) {
      final from = math.max(0, i - half);
      final to = math.min(n, i + half + 1);
      out[i] = (prefix[to] - prefix[from]) / (to - from);
    }
    return out;
  }

  static double _max(Float64List values) {
    var m = 0.0;
    for (final v in values) {
      if (v > m) m = v;
    }
    return m;
  }

  /// In-place radix-2 FFT; the length must be a power of two.
  static void _fft(Float64List re, Float64List im) {
    final n = re.length;
    for (var i = 1, j = 0; i < n; i++) {
      var bit = n >> 1;
      for (; (j & bit) != 0; bit >>= 1) {
        j ^= bit;
      }
      j ^= bit;
      if (i < j) {
        final tr = re[i];
        re[i] = re[j];
        re[j] = tr;
        final ti = im[i];
        im[i] = im[j];
        im[j] = ti;
      }
    }
    for (var size = 2; size <= n; size <<= 1) {
      final angle = -2 * math.pi / size;
      final wRe = math.cos(angle), wIm = math.sin(angle);
      final half = size >> 1;
      for (var start = 0; start < n; start += size) {
        var curRe = 1.0, curIm = 0.0;
        for (var k = 0; k < half; k++) {
          final a = start + k, b = a + half;
          final tRe = re[b] * curRe - im[b] * curIm;
          final tIm = re[b] * curIm + im[b] * curRe;
          re[b] = re[a] - tRe;
          im[b] = im[a] - tIm;
          re[a] += tRe;
          im[a] += tIm;
          final nextRe = curRe * wRe - curIm * wIm;
          curIm = curRe * wIm + curIm * wRe;
          curRe = nextRe;
        }
      }
    }
  }
}
