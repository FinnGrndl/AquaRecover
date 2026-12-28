import 'dart:typed_data';

import 'package:aqua_recover/core/models/restoration_settings.dart';
import 'package:aqua_recover/core/processing/video_cube_track.dart';
import 'package:aqua_recover/core/processing/video_lut_baker.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:image/image.dart' as img;

Uint8List _frame(int r, int g, int b) {
  final image = img.Image(width: 32, height: 24);
  for (final pixel in image) {
    // Some contrast, so the correction has a range to work with.
    final shade = .5 + .5 * pixel.x / 31;
    pixel.setRgb(r * shade, g * shade, b * shade);
  }
  return img.encodePng(image);
}

void main() {
  const settings = RestorationSettings();

  test('short clips keep one correction from five frames', () {
    for (final duration in [0.0, 8.0, 39.9, double.nan]) {
      final sampling = VideoSceneSampling.forDuration(duration);
      expect(sampling.followsLight, isFalse);
      expect(sampling.times, hasLength(5));
      expect(sampling.window(0), [0, 1, 2, 3, 4]);
    }
    expect(VideoSceneSampling.forDuration(10).times, [1, 3, 5, 7, 9]);
  });

  test('long clips are measured along their length', () {
    final minute = VideoSceneSampling.forDuration(60);
    expect(minute.followsLight, isTrue);
    expect(minute.times, hasLength(15));
    expect(minute.window(7), [4, 5, 6, 7, 8, 9, 10]);
    // The ends look only inwards.
    expect(minute.window(0), [0, 1, 2, 3]);

    final hour = VideoSceneSampling.forDuration(3600);
    expect(hour.times, hasLength(40));
    expect(hour.times.last, lessThan(3600));
    expect(hour.window(20), [19, 20, 21]);
  });

  test('blends between tables and holds the ends', () {
    ColorCube flat(int value) =>
        ColorCube(2, Uint8List(24)..fillRange(0, 24, value));
    final track = ColorCubeTrack([10, 20, 40], [flat(0), flat(100), flat(200)]);
    expect(track.at(0).rgb.first, 0);
    expect(track.at(15).rgb.first, 50);
    expect(track.at(20).rgb.first, 100);
    expect(track.at(30).rgb.first, 150);
    expect(track.at(99).rgb.first, 200);
    expect(() => ColorCubeTrack([0], []), throwsArgumentError);
  });

  test('a short clip bakes the same table as before', () async {
    final frames = [for (var i = 0; i < 5; i++) _frame(40, 120, 150 + i * 5)];
    final track = await ColorCubeTrack.bake(
      frames,
      VideoSceneSampling.forDuration(12),
      settings,
      size: 5,
    );
    final before = await VideoLutBaker.bakeFromEncodedFrames(
      frames,
      settings,
      size: 5,
    );
    expect(track.isSteady, isTrue);
    expect(track.cubes.single.rgb, before.rgb);
  });

  test('the correction follows a descent', () async {
    final sampling = VideoSceneSampling.forDuration(120);
    final count = sampling.times.length;
    final frames = <Uint8List?>[
      // Red fades from shallow to deep.
      for (var i = 0; i < count; i++) _frame(130 - 100 * i ~/ count, 150, 160),
    ];
    // Unreadable frames leave a gap, they do not shift the others.
    frames[3] = null;
    frames[4] = Uint8List(0);
    final track = await ColorCubeTrack.bake(
      frames,
      sampling,
      settings,
      size: 9,
    );
    expect(track.isSteady, isFalse);
    expect(track.times, sampling.times);
    // What the water turns a grey card into needs more red the deeper it is.
    int red(double seconds) {
      final cube = track.at(seconds);
      return cube.rgb[((4 * 9 + 4) * 9 + 2) * 3];
    }

    expect(red(115), greaterThan(red(5) + 20));
  });

  test('fails when no frame is readable', () {
    expect(
      ColorCubeTrack.bake(
        List.filled(5, null),
        VideoSceneSampling.forDuration(5),
        settings,
      ),
      throwsFormatException,
    );
  });
}
