import 'dart:convert';
import 'dart:io';

import 'package:aqua_recover/core/models/restoration_settings.dart';
import 'package:aqua_recover/core/processing/underwater_processor.dart';
import 'package:image/image.dart' as img;

/// Rewrites the colours in `test/fixtures/water_colours.json`, which the
/// Apple renderer is checked against, after an intended colour change.
void main() {
  final file = File('test/fixtures/water_colours.json');
  final reference = jsonDecode(file.readAsStringSync()) as Map<String, Object?>;
  final shades = [
    for (final shade in reference['shades']! as List)
      (shade as List).cast<int>(),
  ];
  final band = reference['bandHeight']! as int;
  final width = reference['width']! as int;
  final source = img.Image(
    width: width,
    height: band * shades.length,
    numChannels: 4,
  );
  for (final pixel in source) {
    final [r, g, b] = shades[pixel.y ~/ band];
    pixel.setRgba(r, g, b, 255);
  }
  final presets = reference['presets']! as Map<String, Object?>;
  for (final name in presets.keys) {
    final settings = RestorationPreset.values.byName(name).settings;
    final output = const UnderwaterProcessor().restoreImage(source, settings);
    presets[name] = {
      'settings': {
        for (final MapEntry(:key, :value) in settings.toJson().entries)
          if (value is num && key != 'presetStrength') key: value,
      },
      'expected': [
        for (var i = 0; i < shades.length; i++)
          () {
            final p = output.getPixel(width ~/ 2, i * band + band ~/ 2);
            return [p.r, p.g, p.b];
          }(),
      ],
    };
  }
  file.writeAsStringSync(
    '${const JsonEncoder.withIndent('  ').convert(reference)}\n',
  );
}
