import 'dart:convert';
import 'dart:io';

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

  group('open water keeps its hue', () {
    // Shades measured in blue-water dive photos, from the dark bottom of the
    // frame to the bright surface.
    const shades = [
      [3, 26, 64],
      [3, 44, 105],
      [1, 70, 90],
      [3, 68, 142],
      [7, 93, 149],
      [0, 164, 207],
    ];
    img.Image scene() => _paint(60, 60, (x, y) => shades[y ~/ 10]);

    for (final preset in RestorationPreset.values) {
      if (preset == RestorationPreset.none) continue;
      test(preset.name, () {
        final photo = _processor.restoreImage(scene(), preset.settings);
        for (var i = 0; i < shades.length; i++) {
          final p = photo.getPixel(30, i * 10 + 5);
          final reason = '${shades[i]} became ${p.r}, ${p.g}, ${p.b}';
          expect(p.r, lessThanOrEqualTo(p.g * 1.05 + 4), reason: reason);
          expect(p.b, greaterThanOrEqualTo(p.g * .88), reason: reason);
        }
      });
    }

    test('in the colour table used for video', () {
      const size = 17;
      final cube = _processor.bakeColorLattice(
        scene(),
        RestorationPreset.deep.settings,
        size: size,
      );
      // Node 0/6/10 is about 0, 96, 159: open blue water.
      const i = (10 * size * size + 6 * size) * 3;
      expect(cube[i], lessThanOrEqualTo(cube[i + 1] * 1.05 + 4));
      expect(cube[i + 2], greaterThan(cube[i + 1]));
    });

    test('while a warm subject still recovers its red', () {
      final source = _paint(
        64,
        64,
        (x, y) => x > 44 && y > 44 ? [70, 110, 100] : [5, 100, 130],
      );
      final p = _processor
          .restoreImage(source, RestorationPreset.auto.settings)
          .getPixel(56, 56);
      expect(p.r, greaterThan(p.g));
    });
  });

  // tool/apple_colour_check compares the Core Image kernels with this file.
  test('reference colours shared with the Apple renderer are current', () {
    final reference =
        jsonDecode(File('test/fixtures/water_colours.json').readAsStringSync())
            as Map<String, Object?>;
    final shades = [
      for (final shade in reference['shades']! as List)
        (shade as List).cast<int>(),
    ];
    final band = reference['bandHeight']! as int;
    final width = reference['width']! as int;
    final presets = reference['presets']! as Map<String, Object?>;
    final source = _paint(
      width,
      band * shades.length,
      (x, y) => shades[y ~/ band],
    );
    for (final MapEntry(key: name, :value) in presets.entries) {
      final entry = value! as Map<String, Object?>;
      final settings = RestorationPreset.values.byName(name).settings;
      final json = settings.toJson();
      expect(entry['settings'], {
        for (final MapEntry(:key, :value) in json.entries)
          if (value is num && key != 'presetStrength') key: value,
      }, reason: '$name settings');
      final output = _processor.restoreImage(source, settings);
      final expected = entry['expected']! as List;
      for (var i = 0; i < shades.length; i++) {
        final p = output.getPixel(width ~/ 2, i * band + band ~/ 2);
        final actual = [p.r, p.g, p.b];
        for (var c = 0; c < 3; c++) {
          expect(
            actual[c],
            closeTo((expected[i] as List)[c] as num, 3),
            reason: '$name ${shades[i]} became $actual',
          );
        }
      }
    }
  });
}
