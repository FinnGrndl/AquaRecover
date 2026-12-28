import 'dart:isolate';
import 'dart:math' as math;
import 'dart:typed_data';

import 'package:image/image.dart' as img;

import '../models/lut_profile.dart';
import '../models/restoration_settings.dart';
import 'video_lut_baker.dart';

/// Decides which frames of a clip describe its light, and how far each moment
/// looks around itself.
///
/// Light changes over a dive: red fades on the way down and returns on the way
/// up. One correction for a long clip is a compromise that fits neither end.
/// Following every frame would be worse, because colours would pump whenever
/// the camera pans from the reef to open water. So long clips are measured
/// every few seconds, and each moment averages about 24 seconds around it: a
/// pan passes unnoticed, a descent does not.
///
/// `AquaMediaPipeline.swift` uses the same numbers.
class VideoSceneSampling {
  VideoSceneSampling._(this.duration, this.times, this._halfWindow);

  factory VideoSceneSampling.forDuration(double duration) {
    final safe = duration.isFinite && duration > 0 ? duration : 0.0;
    final follows = safe >= followFromSeconds;
    final count = follows
        ? (safe / _secondsPerFrame).ceil().clamp(_steadyFrames, _maxFrames)
        : _steadyFrames;
    return VideoSceneSampling._(
      safe,
      [for (var i = 0; i < count; i++) safe * (2 * i + 1) / (2 * count)],
      follows ? math.max(_minHalfWindow, safe / count * 1.5) : double.infinity,
    );
  }

  /// Shorter clips keep one correction from start to end.
  static const followFromSeconds = 40.0;

  static const _steadyFrames = 5;
  static const _maxFrames = 40;
  static const _secondsPerFrame = 4.0;
  static const _minHalfWindow = 12.0;

  final double duration;

  /// When to sample, in seconds from the start of the exported range.
  final List<double> times;
  final double _halfWindow;

  bool get followsLight => _halfWindow.isFinite;

  /// Long side of the sampled frames. A followed clip reads many of them and
  /// needs only their colour statistics.
  int get frameDimension =>
      followsLight ? 192 : VideoLutBaker.sampleMaxDimension;

  /// The samples that describe the light around sample [index].
  Iterable<int> window(int index) sync* {
    for (var i = 0; i < times.length; i++) {
      if ((times[i] - times[index]).abs() <= _halfWindow) yield i;
    }
  }
}

/// Colour tables along a clip. Moments between two tables are blended, which
/// equals cross-fading the two graded pictures.
class ColorCubeTrack {
  ColorCubeTrack(this.times, this.cubes) {
    if (cubes.isEmpty || cubes.length != times.length) {
      throw ArgumentError.value(times.length, 'times', 'one per cube');
    }
  }

  ColorCubeTrack.steady(ColorCube cube) : this(const [0], [cube]);

  /// Seconds from the start of the exported range, ascending.
  final List<double> times;
  final List<ColorCube> cubes;

  bool get isSteady => cubes.length == 1;

  ColorCube at(double seconds) {
    if (seconds <= times.first) return cubes.first;
    if (seconds >= times.last) return cubes.last;
    var next = 1;
    while (times[next] < seconds) {
      next++;
    }
    final from = cubes[next - 1];
    final to = cubes[next];
    final t = (seconds - times[next - 1]) / (times[next] - times[next - 1]);
    final rgb = Uint8List(from.rgb.length);
    for (var i = 0; i < rgb.length; i++) {
      rgb[i] = (from.rgb[i] + (to.rgb[i] - from.rgb[i]) * t).round();
    }
    return ColorCube(from.size, rgb);
  }

  /// Bakes on a worker isolate. [frames] holds one encoded picture per
  /// [VideoSceneSampling.times] entry; null or empty where none was readable.
  static Future<ColorCubeTrack> bake(
    List<Uint8List?> frames,
    VideoSceneSampling sampling,
    RestorationSettings settings, {
    LutProfile lutProfile = LutProfile.none,
    int size = VideoLutBaker.defaultSize,
  }) async {
    final times = sampling.times;
    if (frames.length != times.length) {
      throw ArgumentError.value(frames.length, 'frames', 'one per sample');
    }
    final windows = [
      if (sampling.followsLight)
        for (var i = 0; i < times.length; i++) sampling.window(i).toList()
      else
        [for (var i = 0; i < times.length; i++) i],
    ];
    final settingsJson = settings.toJson();
    final lutJson = lutProfile.toJson();
    final (keys, tables) = await Isolate.run(() async {
      final decoded = [
        for (final bytes in frames)
          bytes == null || bytes.isEmpty ? null : img.decodeImage(bytes),
      ];
      if (decoded.every((frame) => frame == null)) {
        throw const FormatException('No video frame could be decoded.');
      }
      final settings = RestorationSettings.fromJson(settingsJson);
      final lut = LutProfile.fromJson(lutJson);
      final keys = <int>[];
      final tables = <TransferableTypedData>[];
      for (var i = 0; i < windows.length; i++) {
        final scene = [for (final index in windows[i]) ?decoded[index]];
        if (scene.isEmpty) continue;
        final cube = await const VideoLutBaker().bake(
          scene,
          settings,
          lutProfile: lut,
          size: size,
        );
        keys.add(i);
        tables.add(TransferableTypedData.fromList([cube.rgb]));
      }
      return (keys, tables);
    }, debugName: 'AquaRecover LUT track bake');
    final cubes = [
      for (final table in tables)
        ColorCube(size, table.materialize().asUint8List()),
    ];
    return sampling.followsLight
        ? ColorCubeTrack([for (final key in keys) times[key]], cubes)
        : ColorCubeTrack.steady(cubes.single);
  }
}
