import 'package:aqua_recover/core/models/restoration_settings.dart';
import 'package:aqua_recover/core/processing/underwater_processor.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:image/image.dart' as img;

const _processor = UnderwaterProcessor();

img.Image _paint(int width, int height, List<int> Function(int x, int y) rgb) {
  final image = img.Image(width: width, height: height, numChannels: 4);
  for (var y = 0; y < height; y++) {
    for (var x = 0; x < width; x++) {
      final c = rgb(x, y);
      image.setPixelRgba(x, y, c[0], c[1], c[2], 255);
    }
  }
  return image;
}

void main() {
  test('water that drifts from cyan to blue has no hard colour step', () {
    // Blue/green runs from 1.0 to 1.3 in steps of about 0.005.
    final source = _paint(64, 32, (x, y) => [6, 160, 160 + (x * 48 ~/ 63)]);
    final output = _processor.restoreImage(
      source,
      RestorationPreset.auto.settings.copyWith(clarity: 0, sharpness: 0),
    );
    for (var x = 1; x < 64; x++) {
      final step = (output.getPixel(x, 16).r - output.getPixel(x - 1, 16).r)
          .abs();
      expect(step, lessThan(14), reason: 'red jumps at column $x');
    }
  });

  test('a very dark scene is lifted without blowing out the water', () {
    // Shades of a manta photo taken in near darkness.
    const shades = [
      [0, 15, 41],
      [1, 19, 44],
      [3, 32, 56],
      [2, 44, 79],
      [1, 50, 99],
    ];
    final source = _paint(60, 60, (x, y) => shades[y ~/ 12]);
    final output = _processor.restoreImage(
      source,
      RestorationPreset.deep.settings,
    );
    final surface = output.getPixel(30, 54);
    printOnFailure('$surface');
    expect(surface.g, lessThan(215));
    expect(surface.b, greaterThan(140));
  });

  test('a torch-lit subject keeps its colour in a red-starved scene', () {
    // 169/161/155 is an almost neutral subject with its red intact.
    final source = _paint(
      64,
      64,
      (x, y) => x > 50 && y > 50 ? [169, 161, 155] : [13, 85, 96],
    );
    final output = _processor.restoreImage(
      source,
      RestorationPreset.auto.settings,
    );
    final subject = output.getPixel(58, 58);
    expect(subject.r / subject.g, lessThan(1.25));
    expect(subject.b / subject.g, greaterThan(.82));
  });
}
