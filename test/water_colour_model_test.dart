import 'dart:math' as math;
import 'dart:typed_data';

import 'package:aqua_recover/core/models/restoration_settings.dart';
import 'package:aqua_recover/core/processing/underwater_processor.dart';
import 'package:aqua_recover/core/processing/water_colour_model.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:image/image.dart' as img;

/// A board of everyday colours, from a fixed list.
const _board = [
  [200, 60, 50], [225, 130, 45], [235, 200, 70], [90, 150, 60], //
  [60, 110, 70], [110, 80, 60], [205, 160, 135], [150, 110, 90], //
  [235, 235, 230], [170, 170, 168], [110, 110, 110], [50, 50, 52], //
  [70, 90, 150], [150, 70, 110], [210, 190, 160], [30, 40, 35], //
];

img.Image _picture(List<List<int>> colours) {
  final image = img.Image(width: 80, height: 80, numChannels: 4);
  for (final pixel in image) {
    final [r, g, b] = colours[pixel.y ~/ 20 * 4 + pixel.x ~/ 20];
    pixel.setRgba(r, g, b, 255);
  }
  return image;
}

double _toLinear(num v) {
  final x = v / 255;
  return x <= .04045 ? x / 12.92 : math.pow((x + .055) / 1.055, 2.4).toDouble();
}

int _toSrgb(double x) {
  final v = x <= .0031308 ? x * 12.92 : 1.055 * math.pow(x, 1 / 2.4) - .055;
  return (v * 255).round().clamp(0, 255);
}

/// The board as a camera sees it at [depth] metres from 1.5 metres away.
List<List<int>> _underWater(List<double> perMetre, double depth) {
  final strongest = perMetre.reduce(math.max);
  return [
    for (final colour in _board)
      [
        for (var c = 0; c < 3; c++)
          () {
            final sun = math.pow(perMetre[c], depth);
            final through = math.pow(perMetre[c], 1.5);
            final glow = .5 * sun * math.log(strongest) / math.log(perMetre[c]);
            final light =
                _toLinear(colour[c]) * sun * through + glow * (1 - through);
            return _toSrgb(light * 1.6 / math.pow(strongest, depth));
          }(),
      ],
  ];
}

/// Mean distance of the colours from [_board], ignoring brightness.
double _colourError(List<List<num>> colours) {
  var sum = 0.0;
  for (var i = 0; i < _board.length; i++) {
    List<double> share(List<num> c) {
      final total = math.max(1, c[0] + c[1] + c[2]);
      return [for (final v in c) v / total];
    }

    final a = share(colours[i]), b = share(_board[i]);
    for (var c = 0; c < 3; c++) {
      sum += (a[c] - b[c]).abs();
    }
  }
  return sum / _board.length;
}

List<List<num>> _restored(List<List<int>> colours) {
  final output = const UnderwaterProcessor().restoreImage(
    _picture(colours),
    RestorationPreset.auto.settings,
  );
  return [
    for (var i = 0; i < _board.length; i++)
      () {
        final p = output.getPixel(i % 4 * 20 + 10, i ~/ 4 * 20 + 10);
        return [p.r, p.g, p.b];
      }(),
  ];
}

void main() {
  // Transmission per metre of clear ocean and of coastal water.
  const waters = {
    'blue ocean': ([.80, .925, .94], 10.0),
    'green coast': ([.71, .82, .80], 5.0),
  };
  for (final MapEntry(key: name, value: (water, depth)) in waters.entries) {
    test('brings back known colours from $name', () {
      final dive = _underWater(water, depth);
      final before = _colourError(dive);
      final colours = _restored(dive);
      final after = _colourError(colours);
      printOnFailure('$before -> $after: $colours');
      expect(after, lessThan(before * .6));
      final [r, g, b] = colours[0];
      expect(r, greaterThan(math.max(g, b) * 1.3), reason: 'red stays red');
    });
  }

  test('a picture from above water keeps its colours', () {
    final colours = _restored(_board);
    printOnFailure('$colours');
    expect(_colourError(colours), lessThan(.11));
  });

  test('a picture without colour stays without colour', () {
    for (final preset in RestorationPreset.values) {
      for (final step in [0, 16]) {
        final image = img.Image(width: 80, height: 80, numChannels: 4);
        for (final pixel in image) {
          final v = (pixel.x ~/ 5) * step;
          pixel.setRgba(v, v, v, 255);
        }
        final out = const UnderwaterProcessor().restoreImage(
          image,
          preset.settings,
        );
        for (final p in out) {
          final spread =
              math.max(p.r, math.max(p.g, p.b)) -
              math.min(p.r, math.min(p.g, p.b));
          expect(spread, lessThanOrEqualTo(2), reason: preset.name);
        }
      }
    }
  });

  test('the table covers the whole range and changes smoothly', () {
    final samples = WaterSceneSamples();
    for (final [r, g, b] in _underWater(waters['blue ocean']!.$1, 10)) {
      samples.add(r, g, b);
    }
    final lattice = WaterColourModel.bundled().lattice(samples.features());
    const n = WaterColourModel.latticeSize;
    expect(lattice, hasLength(n * n * n * 3));
    final colour = Float64List(3);
    var last = 0.0;
    for (var v = 0; v <= 255; v += 5) {
      WaterColourModel.sample(
        lattice,
        v * .2,
        v.toDouble(),
        v.toDouble(),
        colour,
      );
      for (final channel in colour) {
        expect(channel, inInclusiveRange(0, 255));
      }
      // White stays white, so the last cell before it may be steeper.
      if (v < 240) expect((colour[1] - last).abs(), lessThan(12));
      last = colour[1];
    }
  });
}
